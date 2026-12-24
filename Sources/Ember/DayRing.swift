import EmberCore
import SwiftUI

/// The day as a 24-hour ring, noon at the top, painted with the color the screen will have.
/// Dragging a dot changes when a period starts. The middle shows and toggles what's on now.
struct DayRing: View {
    @ObservedObject var model: AppModel
    @Environment(\.theme) private var theme
    @State private var dragging: Period?
    @State private var hoveringCenter = false

    static let size: CGFloat = 232
    private let band: CGFloat = 16
    private var radius: CGFloat { (Self.size - band) / 2 - 5 }
    private var scheduled: Bool { model.settings.schedule.enabled }

    var body: some View {
        ZStack {
            halo
            ring
            marks
            if scheduled {
                nowMark
                ForEach(Period.allCases, id: \.self, content: handle)
            }
            center
        }
        .frame(width: Self.size, height: Self.size)
        .coordinateSpace(.named("ring"))
    }

    // MARK: Parts

    private var halo: some View {
        Circle()
            .stroke(theme.light(), lineWidth: band)
            .frame(width: radius * 2, height: radius * 2)
            .blur(radius: 26)
            .opacity(0.12 + 0.3 * model.shown.position)
            .accessibilityHidden(true)
    }

    private var ring: some View {
        Circle()
            .stroke(AngularGradient(stops: stops, center: .center, startAngle: .degrees(90), endAngle: .degrees(450)),
                    lineWidth: band)
            .frame(width: radius * 2, height: radius * 2)
            .accessibilityHidden(true)
    }

    private var stops: [Gradient.Stop] {
        guard scheduled else {
            return [Gradient.Stop(color: theme.light(model.look.changesColor ? 0.85 : 0.4), location: 0)]
        }
        return (0...144).map { i in
            let p = Double(i) / 144
            let sky = color(atMinute: p * 1440)
            return .init(color: theme.spectrum(sky.position, block: sky.block, 0.85), location: p)
        }
    }

    /// Blends for a while either side of each start time so the ring reads as a changing sky.
    private func color(atMinute m: Double) -> (position: Double, block: Double) {
        let s = model.settings.schedule
        let half = 20.0
        func gap(_ from: Double, _ to: Double) -> Double { (to - from + 1440).truncatingRemainder(dividingBy: 1440) }
        let current = Period.allCases.min { gap(Double(s[$0].minute), m) < gap(Double(s[$1].minute), m) }!
        let next = s.following(current)
        let previous = Period.allCases.first { s.following($0) == current }!
        let since = gap(Double(s[current].minute), m), until = gap(m, Double(s[next].minute))
        func mix(_ other: Period, _ k: Double) -> (position: Double, block: Double) {
            let a = s[current].look, b = s[other].look
            let block = (model.settings.block(a), model.settings.block(b))
            return (a.position + (b.position - a.position) * k, block.0 + (block.1 - block.0) * k)
        }
        if since < half { return mix(previous, 0.5 - since / half / 2) }
        if until < half { return mix(next, 0.5 - until / half / 2) }
        return mix(current, 0)
    }

    private var marks: some View {
        ZStack {
            Image(systemName: "sun.max.fill").offset(y: -(radius - 22))
            Image(systemName: "moon.fill").offset(y: radius - 22)
        }
        .font(.system(size: 10))
        .foregroundStyle(theme.secondary)
        .opacity(scheduled ? 1 : 0)
        .accessibilityHidden(true)
    }

    private var nowMark: some View {
        let c = Calendar.current.dateComponents([.hour, .minute], from: model.now)
        let m = Double((c.hour ?? 0) * 60 + (c.minute ?? 0))
        return Capsule().fill(theme.background)
            .frame(width: 3, height: band)
            .offset(y: -radius)
            .rotationEffect(.degrees((m - 720) / 4))
            .accessibilityLabel("Now")
    }

    private func handle(_ p: Period) -> some View {
        let minute = model.settings.schedule[p].minute
        let angle = (Double(minute) - 720) / 1440 * 2 * .pi
        let selected = model.selected == p
        return Circle()
            .fill(theme.background)
            .overlay(Circle().strokeBorder(theme.primary, lineWidth: selected ? 3 : 2))
            .frame(width: 22, height: 22)
            .scaleEffect(dragging == p ? 1.15 : 1)
            .animation(.snappy(duration: 0.15), value: dragging)
            .contentShape(Circle().inset(by: -7))
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("ring"))
                .onChanged { drag in
                    if dragging == nil {
                        dragging = p
                        model.select(p)
                    }
                    guard abs(drag.translation.width) + abs(drag.translation.height) > 2 else { return }
                    let c = Self.size / 2
                    let a = atan2(drag.location.x - c, c - drag.location.y)
                    let raw = 720 + a / (2 * .pi) * 1440
                    let snapped = (Int((raw / 5).rounded()) * 5 + 1440) % 1440
                    let before = model.settings.schedule[p].minute
                    model.move(p, to: snapped)
                    let after = model.settings.schedule[p].minute
                    if before / 60 != after / 60 { Haptics.tick() }
                }
                .onEnded { _ in dragging = nil })
            .offset(x: sin(angle) * radius, y: -cos(angle) * radius)
            .accessibilityElement()
            .accessibilityLabel("\(p.name) starts")
            .accessibilityValue(minute.asTime)
            .accessibilityAdjustableAction { model.move(p, to: (minute + ($0 == .increment ? 15 : 1425)) % 1440) }
    }

    private var center: some View {
        let position = model.shown.position
        return Button(action: model.toggleOn) {
            ZStack {
                Circle().fill(theme.background)
                Circle().fill(RadialGradient(
                    stops: [.init(color: .clear, location: 0.45),
                            .init(color: theme.light().opacity(0.10 + 0.32 * position), location: 1)],
                    center: .center, startRadius: 0, endRadius: 70))
                Circle().strokeBorder(theme.light().opacity(0.25 + 0.5 * position), lineWidth: 1)
                VStack(spacing: 3) {
                    Text(title)
                        .font(.system(size: dragging == nil ? 21 : 25, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.primary)
                    Text(subtitle)
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(theme.secondary)
                }
                Image(systemName: "power")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primary)
                    .offset(y: 43)
                    .opacity(hoveringCenter ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: hoveringCenter)
            }
            .frame(width: 140, height: 140)
            .contentShape(Circle())
        }
        .buttonStyle(QuietButton())
        .onHover { hoveringCenter = $0 }
        .accessibilityLabel("Ember")
        .accessibilityValue("\(title), \(subtitle)")
        .accessibilityHint("Turns the color shift on or off")
    }

    private var title: String {
        if let dragging { return model.settings.schedule[dragging].minute.asTime }
        if !model.settings.isOn && !model.isPreviewing && model.dragged == nil { return "Off" }
        return Spectrum.name(model.look.position, blocked: model.settings.block(model.look) > 0.5)
    }

    private var subtitle: String {
        if let dragging { return "\(dragging.name) starts" }
        let l = model.look, p = l.position
        if !l.changesColor { return "No change" }
        if l.blocksBlue { return "Blue filter \(Int((model.settings.filterStrength * 100).rounded()))%" }
        return p > Spectrum.candlelight ? "Below 1900K" : "\(Int((Spectrum.kelvin(p) / 50).rounded()) * 50)K"
    }
}

extension Period {
    var name: String {
        switch self {
        case .day: "Day"
        case .evening: "Evening"
        case .night: "Night"
        }
    }
}

extension Int {
    /// Minutes after midnight in the user's own clock format.
    var asTime: String {
        let date = Calendar.current.date(bySettingHour: self / 60, minute: self % 60, second: 0, of: Date()) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }
}
