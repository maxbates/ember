import EmberCore
import SwiftUI

/// The whole app on one surface. Nothing appears, disappears or changes size.
struct CanvasView: View {
    @ObservedObject var model: AppModel
    static let size = CGSize(width: 324, height: 698)

    private var theme: Theme { Theme(model.shown) }
    @State private var hovered: Point?
    @State private var grab: (start: CGFloat, moved: Bool)?

    var body: some View {
        VStack(spacing: 0) {
            DayRing(model: model)
            periods.padding(.top, 14)
            status.padding(.top, 8)
            spectrum.padding(.top, 14)
            hues.padding(.top, 12)
            divider
            filter
            divider
            switches
            Spacer(minLength: 0)
            footer
        }
        .font(.system(size: 13, weight: .medium, design: .rounded))
        .padding(EdgeInsets(top: 22, leading: 24, bottom: 16, trailing: 24))
        .frame(width: Self.size.width, height: Self.size.height)
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .environment(\.theme, theme)
        .environment(\.shortcutKeysHeld, model.shortcutKeysHeld)
    }

    // MARK: Schedule

    private var periods: some View {
        let on = model.settings.schedule.enabled
        return HStack(spacing: 4) {
            ForEach(Period.allCases, id: \.self) { p in
                let point = model.settings.schedule[p]
                Button { model.select(p) } label: {
                    VStack(spacing: 2) {
                        HStack(spacing: 5) {
                            Circle().fill(theme.spectrum(point.look.position, block: model.settings.block(point.look))).frame(width: 7, height: 7)
                            Text(p.name).foregroundStyle(theme.primary)
                        }
                        Text(point.minute.asTime)
                            .font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                            .foregroundStyle(theme.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 42)
                    .background(on && model.selected == p ? theme.raised : .clear,
                                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(QuietButton())
                .accessibilityAddTraits(on && model.selected == p ? .isSelected : [])
            }
        }
        .opacity(on ? 1 : 0.4)
    }

    private var status: some View {
        Text(statusText)
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(theme.secondary)
            .lineLimit(1).minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity).frame(height: 14)
    }

    private var statusText: String {
        let s = model.settings
        if !BackdropFilter.isSupported { return "This version of macOS isn't supported yet" }
        if model.fluxIsRunning { return "Quit f.lux to avoid a double tint" }
        if let p = model.dragged ?? hovered { return "\(p.name) point. Click or press \(Shortcut(p).key) to use it, drag to move it" }
        guard s.schedule.enabled else { return "Same color all day" }
        if model.isPreviewing { return "Previewing \(model.selected.name.lowercased())" }
        let next = s.schedule.following(model.period)
        let time = s.schedule[next].minute.asTime
        if model.isOverridden { return "Changed until \(time). Click \(model.period.name) to undo" }
        return "\(next.name) begins at \(time)"
    }

    // MARK: Color

    private static let barHeight: CGFloat = 34
    private static let span = size.width - 48 - barHeight
    /// Red on the left, matching [ for redder and ] for cooler, and E, R, Y on the keyboard.
    private static func x(_ position: Double) -> CGFloat { barHeight / 2 + (1 - position) * span }

    private var spectrum: some View {
        VStack(spacing: 3) {
            TrackSlider(name: "Color", valueText: Spectrum.name(model.look.position, blocked: model.settings.block(model.look) > 0.5),
                        value: 1 - model.look.position, height: Self.barHeight,
                        set: { model.setPosition(1 - $0) }) {
                LinearGradient(stops: (0...40).map {
                    let x = Double($0) / 40
                    return .init(color: theme.spectrum(1 - x, 0.92), location: x)
                }, startPoint: .leading, endPoint: .trailing)
                .padding(.horizontal, Self.barHeight / 2)
                .background(HStack(spacing: 0) { theme.spectrum(1, 0.92); theme.spectrum(0, 0.92) })
            }
            ZStack(alignment: .topLeading) {
                ForEach(Point.allCases, id: \.self, content: marker)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 24, alignment: .top)
            .coordinateSpace(.named("points"))
        }
    }

    /// A point hanging from its place on the bar.
    private func marker(_ p: Point) -> some View {
        let position = model.settings.points[p], active = model.look == model.settings.look(at: p)
        return VStack(spacing: 2) {
            Capsule().fill(active ? theme.primary : theme.secondary).frame(width: 2, height: 4)
            KeyCap(Shortcut(p), active: active).scaleEffect(model.dragged == p ? 1.15 : 1)
        }
        .frame(width: 18)
        .contentShape(Rectangle())
        .onHover { hovered = $0 ? p : hovered == p ? nil : hovered }
        .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("points"))
            .onChanged { drag in
                let g = grab ?? (start: Self.x(position) - drag.startLocation.x, moved: false)
                let moved = g.moved || abs(drag.translation.width) > 3
                grab = (g.start, moved)
                if moved { model.drag(p, to: 1 - (drag.location.x + g.start - Self.barHeight / 2) / Self.span) }
            }
            .onEnded { _ in
                if grab?.moved == true { model.dropPoint() } else { model.use(p) }
                grab = nil
            })
        .offset(x: Self.x(position) - 9)
        .accessibilityElement()
        .accessibilityLabel("\(p.name) point")
        .accessibilityValue(Spectrum.name(position, blocked: p.blocksBlue))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.use(p) }
        .accessibilityAdjustableAction {
            model.drag(p, to: position + ($0 == .increment ? 0.04 : -0.04))
            model.dropPoint()
        }
    }

    private var hues: some View {
        row("Hue range") {
            let r = Pipeline.hueRange(model.shown)
            TrackSlider(name: "Hue range", valueText: percent(model.settings.hues),
                        value: model.settings.hues, set: model.setHues) {
                LinearGradient(colors: [r.low, r.mid, r.high].map { theme.asShown(RGB(1, $0, 0), 0.9) },
                               startPoint: .leading, endPoint: .trailing)
            }
        }
        .disabled(!model.look.blocksBlue)
    }

    // MARK: Filter

    private var divider: some View { Rectangle().fill(theme.raised).frame(height: 1).padding(.vertical, 16) }

    private var filter: some View {
        VStack(spacing: 11) {
            Switch(title: "Filter blue light", isOn: model.look.blocksBlue, shortcut: .block, action: model.toggleBlock)
            row("Strength") {
                let range = Settings.strengthRange, span = range.upperBound - range.lowerBound
                TrackSlider(name: "Filter strength", valueText: percent(model.settings.filterStrength),
                            value: (model.settings.filterStrength - range.lowerBound) / span,
                            set: { model.setFilterStrength(range.lowerBound + $0 * span) }) {
                    LinearGradient(colors: [theme.raised, theme.light(0.9)], startPoint: .leading, endPoint: .trailing)
                }
            }
            .disabled(!model.look.blocksBlue)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }

    private func row(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(title).foregroundStyle(theme.primary).frame(width: 78, alignment: .leading)
            content()
        }
    }

    // MARK: The rest

    private var switches: some View {
        VStack(spacing: 11) {
            Switch(title: "Flip light screens to dark", isOn: model.isFlipped, shortcut: .flip, action: model.toggleFlip)
                .disabled(!model.look.blocksBlue)
            Switch(title: "Follow schedule", isOn: model.settings.schedule.enabled, action: model.toggleSchedule)
            Switch(title: "Open at login", isOn: model.launchesAtLogin) { model.setLaunchAtLogin(!model.launchesAtLogin) }
        }
    }

    private var footer: some View {
        HStack {
            Text("⌃ ⌥ ⌘ with a key works anywhere").foregroundStyle(theme.secondary)
            Spacer()
            Button("Quit") { NSApp.terminate(nil) }.foregroundStyle(theme.secondary).buttonStyle(QuietButton())
        }
        .font(.system(size: 11, weight: .medium, design: .rounded))
    }
}

extension Point {
    var name: String {
        switch self {
        case .ember: "Ember"
        case .red: "Red"
        case .yellow: "Yellow"
        }
    }
}
