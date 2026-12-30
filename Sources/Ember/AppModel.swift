import AppKit
import EmberCore
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var settings: Settings
    /// What is on screen this instant, including halfway through a transition.
    @Published private(set) var shown = Appearance()
    @Published private(set) var now: Moment
    /// A part of the day picked in the panel, shown on screen even though it isn't its time.
    @Published private(set) var preview: Period?
    @Published private(set) var launchesAtLogin = false
    @Published private(set) var fluxIsRunning = false
    @Published private(set) var locationState = LocationFinder.State.off
    @Published var shortcutKeysHeld = false

    private enum Glide { case follow, quick }

    private let overlay = OverlayController()
    private let gamma = DisplayGamma()
    private let location = LocationFinder()
    private var place = Place.estimated(for: .current)
    private var isLocked = false
    private var systemIsDark = false
    private var appearanceObserver: NSKeyValueObservation?
    private var clock: Timer?
    private var animation: Timer?
    private var lastFrame = 0.0
    var closePanel: (() -> Void)?
    private static let key = "settings"
    /// The part of the day last applied. Remembering it lets a shortcut's change last until the
    /// next part, even if Ember is reopened in between.
    private static let appliedKey = "scheduleApplied"

    /// Up to version 2.8 the app had another identifier, and so another place for its settings.
    private static func adoptOldSettings() {
        let new = UserDefaults.standard
        guard Bundle.main.bundleIdentifier != nil, new.object(forKey: key) == nil,
              let old = UserDefaults(suiteName: "local.ember.app") else { return }
        if let v = old.object(forKey: key) { new.set(v, forKey: key) }
    }

    init() {
        Self.adoptOldSettings()
        let saved = UserDefaults.standard.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
        settings = saved
        now = Moment(saved.schedule, at: Date(), place: place)
    }

    func start() {
        Log.system("Start", Report.version + (settings.isOn ? "" : ", off"))
        gamma.note = { Log.system("Display color", $0) }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Log.system("Mac", "sleeps") }
        }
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
                Log.system("Displays changed", "\(NSScreen.screens.count) on")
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
        location.changed = { [weak self] state, place in
            self?.locationState = state
            self?.place = place ?? .estimated(for: .current)
            self?.tick()
        }
        location.start()
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.location.start() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                Log.system("Mac", "wakes")
                self?.tick()
            }
        }
        tick()
    }

    /// The lock screen is drawn above the overlay, where only the display's own tables reach.
    func setLocked(_ locked: Bool) {
        isLocked = locked
        Log.system("Screen", locked ? "locked" : "unlocked")
        render()
    }

    // MARK: State for the panel

    var target: Appearance {
        settings.appearance(of: settings.look(at: now, preview: preview), systemIsDark: systemIsDark)
    }
    /// The look the sliders change.
    var subject: Subject { settings.subject(at: now, preview: preview) }
    var edited: Look { settings.edited(at: now, preview: preview) }
    var isFlipped: Bool { settings.invertsLightScreens(systemIsDark: systemIsDark) }

    func panelOpened() {
        Log.user("Panel", "opened")
        tick()
        launchesAtLogin = SMAppService.mainApp.status == .enabled
        fluxIsRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: "org.herf.Flux").isEmpty
    }

    func panelClosed() {
        Log.user("Panel", "closed")
        shortcutKeysHeld = false
        backToNow()
    }

    // MARK: Shortcuts

    func perform(_ shortcut: Shortcut) {
        preview = nil
        change { s in
            switch shortcut {
            case .power: s.toggleOn(at: now)
            case .shift: s.toggleShift(at: now)
            case .day: s.use(.day)
            case .yellow: s.use(.yellow)
            case .red: s.use(.red)
            case .less: s.warm(by: -0.05, at: now)
            case .more: s.warm(by: 0.05, at: now)
            case .flip: s.toggleInvert(systemIsDark: systemIsDark)
            }
        }
        Log.user("Shortcut \(shortcut.key)", (settings.isOn ? "on, " : "off, ") + settings.look(at: now).summary)
        retarget(.quick)
    }

    // MARK: Panel

    /// Shows a part of the day and lets the sliders change it.
    func pick(_ p: Period) {
        hold(p)
        release()
    }

    /// Keeps a part picked while its times change, even if that makes another part the current one.
    func hold(_ p: Period) {
        change { $0.resume() }
        preview = p
        Log.user("Pick", p.rawValue)
        retarget(.quick)
    }

    /// There's nothing to preview about the part that's already on screen.
    func release() {
        if settings.isOn, settings.schedule.enabled, preview == now.period, !now.isFading { preview = nil }
    }

    func backToNow() {
        preview = nil
        retarget(.quick)
    }

    func resume() {
        change { $0.resume() }
        Log.user("Resume", now.period.rawValue)
    }

    func edit(_ body: (inout Look) -> Void) {
        // Halfway through a fade the sliders would seem to do little, so show the look on its own.
        if preview == nil, now.isFading, settings.schedule.enabled, case .part(let p) = subject, settings.held == nil { preview = p }
        let was = edited
        change(.follow) { $0.edit(at: now, preview: preview, body) }
        let l = edited, name = "Edit \(subject.name)"
        if l.position != was.position { Log.user(name + " warmth", String(format: "%.2f", l.position)) }
        if l.shift != was.shift { Log.user(name + " blue light shift", String(format: "%.2f", l.shift)) }
        if l.white != was.white { Log.user(name + " white level", String(format: "%.2f", l.white)) }
    }

    func move(_ p: Period, to time: Int) {
        change { $0.schedule.move(p, to: time, now.sun) }
        Log.user("Move \(p.rawValue)", settings.schedule[p].startSummary)
    }
    func setFade(_ p: Period, _ minutes: Int) {
        change { $0.schedule.setFade(p, minutes, now.sun) }
        Log.user("Fade \(p.rawValue)", "\(settings.schedule[p].fade) min")
    }
    func follow(_ p: Period, sun: Bool) {
        change { $0.schedule.follow(p, sun: sun, now.sun) }
        // Not the time, which would be that of the sun here.
        Log.user("Start of \(p.rawValue)", sun ? "by the sun" : "by the clock")
    }

    func toggleSchedule() {
        preview = nil
        change { $0.toggleSchedule(at: now) }
        Log.user("Follow schedule", settings.schedule.enabled ? "on" : "off")
        tick()
    }

    func toggleExactLocation() { location.toggle() }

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
        let rescheduled = s.schedule != settings.schedule
        settings = s
        UserDefaults.standard.set(try? JSONEncoder().encode(s), forKey: Self.key)
        if rescheduled { tick(glide) } else { retarget(glide) }
    }

    // MARK: Reporting a problem

    func report() {
        let s = settings
        let looks = Period.allCases.map { "\($0.rawValue): \(s.schedule[$0].startSummary), fade \(s.schedule[$0].fade) min, \(s.schedule[$0].look.summary)" }
            + ["yellow: \(s.yellow.summary)", "red: \(s.red.summary)"]
        let state = [Report.version,
                     "Now: \(s.isOn ? "on" : "off"), schedule \(s.schedule.enabled ? "on" : "off"), \(subject.name), flip \(s.invert.rawValue)\(isFlipped ? " (flipping)" : "")",
                     "Wanted: \(String(format: "warmth %.2f, shift %.2f, white %.2f, flip %.0f", target.position, target.shift, target.white, target.flip))",
                     "Overlay: \(overlay.status)"] + gamma.status + looks
        if let url = Report.url(details: state.joined(separator: "\n"), history: Log.history.lines()) { NSWorkspace.shared.open(url) }
        closePanel?()
    }

    // MARK: Schedule

    private func tick(_ glide: Glide = .quick) {
        now = Moment(settings.schedule, at: Date(), place: place)
        if settings.schedule.enabled, UserDefaults.standard.string(forKey: Self.appliedKey) != now.id {
            UserDefaults.standard.set(now.id, forKey: Self.appliedKey)
            Log.system("Schedule", now.period.rawValue)
            // Being off lasts until turned back on, like any other switch.
            change { if $0.isOn { $0.resume() } }
        }
        retarget(glide)

        // During a fade, steps this small can't be seen.
        let wait = now.isFading ? 1 : min(15, max(0.05, now.untilNext(settings.schedule) * 60))
        clock?.invalidate()
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        timer.tolerance = wait / 10
        RunLoop.main.add(timer, forMode: .common)
        clock = timer
    }

    // MARK: Animation

    private func retarget(_ glide: Glide) {
        let target = self.target
        if glide == .follow {
            // Follow the pointer exactly. A flip still fades.
            shown = Appearance(position: target.position, shift: target.shift, white: target.white, flip: shown.flip)
        } else if animation == nil, shown.isNear(target) {
            shown = target
        }
        render()
        guard shown != target, animation == nil else { return }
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
        shown = shown.eased(toward: target, elapsed: t - lastFrame, time: reduceMotion ? 0 : 0.45)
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
        let pipeline = Pipeline(shown, tables: BackdropFilter.hasTables)
        if isLocked || pipeline.isEmpty { overlay.hide() } else { overlay.show(pipeline) }
        // White gets its color from the display alone, so the lock screen needs nothing else.
        gamma.set(pipeline.display)
    }
}

private extension Subject {
    var name: String {
        switch self {
        case .part(let p): p.rawValue
        case .yellow: "yellow"
        case .red: "red"
        }
    }
}

private extension Part {
    /// Says how far from the sun, but not when that is, which would give away where this Mac is.
    var startSummary: String {
        followsSun ? "sun \(offset >= 0 ? "+" : "")\(offset) min" : String(format: "%02d:%02d", minute / 60, minute % 60)
    }
}
