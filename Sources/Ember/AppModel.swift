import AppKit
import EmberCore
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var settings: Settings
    /// What is on screen this instant, including halfway through a transition.
    @Published private(set) var shown = Appearance(position: 0)
    @Published private(set) var period = Period.day
    /// The period the panel is editing. Previewed on screen while the panel is open.
    @Published private(set) var selected = Period.day
    @Published private(set) var now = Date()
    @Published private(set) var launchesAtLogin = false
    @Published private(set) var fluxIsRunning = false
    @Published var shortcutKeysHeld = false
    /// A point being dragged, shown on screen until it's let go.
    @Published private(set) var dragged: Point?

    private enum Glide { case drag, quick, slow }

    private let overlay = OverlayController()
    private let gamma = DisplayGamma()
    private var isLocked = false
    private var systemIsDark = false
    private var appearanceObserver: NSKeyValueObservation?
    private var clock: Timer?
    private var animation: Timer?
    private var glide = Glide.quick
    private var lastFrame = 0.0
    private var panelIsOpen = false
    private static let key = "settings"
    /// When the period last applied began. Remembering it lets a shortcut's change last until
    /// the next period, even if Ember is reopened in between.
    private static let appliedKey = "scheduleAppliedSince"

    /// Up to version 2.8 the app had another identifier, and so another place for its settings.
    private static func adoptOldSettings() {
        let new = UserDefaults.standard
        guard Bundle.main.bundleIdentifier != nil, new.object(forKey: key) == nil,
              let old = UserDefaults(suiteName: "local.ember.app") else { return }
        for k in [key, appliedKey] { if let v = old.object(forKey: k) { new.set(v, forKey: k) } }
    }

    init() {
        Self.adoptOldSettings()
        settings = UserDefaults.standard.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    func start() {
        appearanceObserver = NSApp.observe(\.effectiveAppearance, options: [.initial]) { [weak self] app, _ in
            MainActor.assumeIsolated {
                self?.systemIsDark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                self?.retarget(.quick)
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.overlay.hide()
                self?.render()
                self?.gamma.refresh()
            }
        }
        for (name, locked) in [("com.apple.screenIsLocked", true), ("com.apple.screenIsUnlocked", false)] {
            DistributedNotificationCenter.default().addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.setLocked(locked) }
            }
        }
        for shortcut in Shortcut.allCases {
            HotKeys.register(key: shortcut.keyCode) { [weak self] in self?.perform(shortcut) }
        }
        tick(glide: .quick)
        clock = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick(glide: .slow) }
        }
        clock?.tolerance = 5
    }

    /// The lock screen is drawn above the overlay, so gamma tables do all the warming there.
    func setLocked(_ locked: Bool) {
        isLocked = locked
        render()
    }

    // MARK: State for the panel

    var target: Appearance {
        settings.appearance(of: look, systemIsDark: systemIsDark)
    }
    var look: Look {
        dragged.map(settings.look(at:)) ?? settings.look(during: period, preview: panelIsOpen ? selected : nil)
    }
    var isPreviewing: Bool { settings.schedule.enabled && selected != period }
    /// The screen differs from the schedule because of a shortcut or the main button.
    var isOverridden: Bool { settings.schedule.enabled && !isPreviewing && (settings.override != nil || !settings.isOn) }
    var isFlipped: Bool { settings.invertsLightScreens(systemIsDark: systemIsDark) }

    func panelOpened() {
        tick(glide: .quick)
        selected = period
        panelIsOpen = true
        launchesAtLogin = SMAppService.mainApp.status == .enabled
        fluxIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "org.herf.Flux").isEmpty
    }

    func panelClosed() {
        panelIsOpen = false
        dragged = nil
        shortcutKeysHeld = false
        selected = period
        retarget(.quick)
    }

    // MARK: Actions

    func perform(_ shortcut: Shortcut) {
        if selected != period { selected = period }
        change { s in
            switch shortcut {
            case .ember: s.toggle(Point.ember, during: period)
            case .red: s.toggle(Point.red, during: period)
            case .yellow: s.toggle(Point.yellow, during: period)
            case .block: s.toggleBlock(during: period)
            case .redder: s.adjust(during: period) { $0.position += 0.04 }
            case .cooler: s.adjust(during: period) { $0.position -= 0.04 }
            case .flip: s.toggleInvert(systemIsDark: systemIsDark)
            }
        }
    }

    func setPosition(_ p: Double) { edit(true) { $0.position = p } }
    func toggleBlock() { edit(false) { $0.blocksBlue.toggle() } }
    func use(_ point: Point) { edit(false) { $0 = settings.look(at: point) } }

    /// Moves a point, showing its color on screen without changing the period being edited.
    func drag(_ point: Point, to position: Double) {
        dragged = point
        change(.drag) { $0.points.move(point, to: position) }
        retarget(.drag)
    }

    func dropPoint() {
        dragged = nil
        retarget(.quick)
    }


    private func edit(_ dragging: Bool, _ body: (inout Look) -> Void) {
        var l = look
        body(&l)
        change(dragging ? .drag : .quick) { $0.edit(l, for: selected, during: period) }
    }

    func setHues(_ h: Double) { change(.drag) { $0.hues = h } }
    func setFilterStrength(_ s: Double) {
        change(.drag) { $0.filterStrength = s }
        shown.block = target.block
        retarget(.drag)
    }
    func toggleFlip() { change { $0.toggleInvert(systemIsDark: systemIsDark) } }

    func toggleOn() {
        if isPreviewing { selected = period }
        change { $0.toggleOn(during: period) }
    }

    func select(_ p: Period) {
        if !settings.schedule.enabled { toggleSchedule() }
        // Choosing the current period while overridden goes back to the schedule.
        if p == period, isOverridden { change { $0.resume() } }
        selected = p
        retarget(.quick)
    }

    func toggleSchedule() {
        change {
            $0.schedule.enabled.toggle()
            $0.resume()
        }
        selected = period
        retarget(.quick)
    }

    func move(_ p: Period, to minute: Int) {
        guard settings.schedule[p].minute != minute else { return }
        change { $0.schedule.move(p, to: minute) }
        tick(glide: .quick)
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { NSLog("Ember: launch at login failed: %@", error.localizedDescription) }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    private func change(_ glide: Glide = .quick, _ body: (inout Settings) -> Void) {
        var s = settings
        body(&s)
        guard s != settings else { return }
        settings = s
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.key)
        retarget(glide)
    }

    // MARK: Schedule

    private func tick(glide: Glide) {
        now = Date()
        let (current, since) = settings.schedule.current(at: now)
        if current != period {
            if selected == period { selected = current }
            period = current
        }
        guard settings.schedule.enabled else { return }
        if UserDefaults.standard.object(forKey: Self.appliedKey) as? Date != since {
            UserDefaults.standard.set(since, forKey: Self.appliedKey)
            change(glide) { $0.resume() }
        }
        retarget(glide)
    }

    // MARK: Animation

    private func retarget(_ glide: Glide) {
        let target = self.target
        if glide == .drag {
            // Follow the pointer exactly. A flip caused by crossing into ember still fades.
            shown.position = target.position
            shown.hues = target.hues
        }
        guard shown != target else { return render() }
        // The clock ticking over mustn't slow down a transition already under way.
        if animation == nil || glide != .slow { self.glide = glide }
        render()
        guard animation == nil else { return }
        lastFrame = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.frame() }
        }
        RunLoop.main.add(timer, forMode: .common)
        animation = timer
    }

    private func frame() {
        let t = ProcessInfo.processInfo.systemUptime
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let time = switch glide {
        case .slow: 20.0
        case .quick, .drag: reduceMotion ? 0 : 0.45
        }
        shown = shown.eased(toward: target, elapsed: t - lastFrame, time: time)
        lastFrame = t
        render()
        if shown == target {
            animation?.invalidate()
            animation = nil
        }
    }

    private func render() {
        guard BackdropFilter.isSupported, !shown.changesNothing else {
            overlay.hide()
            gamma.set(nil)
            return
        }
        if isLocked {
            overlay.hide()
            gamma.set(Spectrum.white(shown.position, block: shown.block))
        } else {
            let pipeline = Pipeline(shown)
            if pipeline.base.isEmpty && pipeline.tint.isEmpty { overlay.hide() } else { overlay.show(pipeline) }
            gamma.set(pipeline.display)
        }
    }
}
