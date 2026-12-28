import EmberCore
import SwiftUI

/// The day from 2 PM to 10 AM, painted with what white and every hue will look like. Each change is a
/// slanted line: its top handle moves the start, and the dot at the bottom sets how long the fade takes.
struct DayMap: View {
    @ObservedObject var model: AppModel
    let width: CGFloat
    @Environment(\.theme) private var theme
    @State private var painting = Painting()

    static let height: CGFloat = 26 + map + 22 + 16
    private static let map: CGFloat = 84
    private var schedule: Schedule { model.settings.schedule }
    private var sun: Sun { model.now.sun }
    private func x(_ t: Double) -> CGFloat { width * t / Double(Schedule.length) }

    var body: some View {
        let starts = schedule.starts(sun)
        ZStack(alignment: .topLeading) {
            Picture(width: Painting.columns, height: Painting.rows, colors: painting.colors(schedule, sun))
                .frame(width: width, height: Self.map)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(Rectangle())
                .onTapGesture { model.pick(schedule.at($0.x / width * Double(Schedule.length), sun).period) }
                .offset(y: 26)
                .accessibilityLabel("Colors through the day")
            sunMark(sun.set, "Sunset", starts)
            sunMark(sun.rise, "Sunrise", starts)
            ForEach(Array(Schedule.order.enumerated()), id: \.element) { i, p in
                let start = Double(starts[i]), end = start + Double(schedule.fade(of: p, sun))
                Path { $0.move(to: CGPoint(x: x(start), y: 26)); $0.addLine(to: CGPoint(x: x(end), y: 26 + Self.map)) }
                    .stroke(theme.background, lineWidth: isPicked(p) ? 3 : 2)
                    .allowsHitTesting(false)
            }
            if model.now.time <= Double(Schedule.length) {
                Capsule().fill(theme.primary)
                    .frame(width: 2, height: Self.map + 12)
                    .padding(1).background(Capsule().fill(theme.background.opacity(0.5)))
                    .offset(x: x(model.now.time) - 2, y: 19)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            ForEach(Array(Schedule.order.enumerated()), id: \.element) { i, p in
                let fade = schedule.fade(of: p, sun)
                Handle(name: "\(p.name) starts", value: Schedule.minute(at: starts[i]).asTime, at: CGPoint(x: x(Double(starts[i])), y: 13), range: width,
                       began: { model.hold(p) }, ended: model.release, step: { model.move(p, to: starts[i] + $0 * 5) },
                       moved: { model.move(p, to: Int(($0 * Double(Schedule.length)).rounded())) }) {
                    Circle().fill(isPicked(p) ? theme.primary : theme.control).frame(width: 19, height: 19)
                        .overlay {
                            if schedule[p].followsSun {
                                Image(systemName: p == .day ? "sunrise.fill" : "sunset.fill").font(.system(size: 9))
                                    .foregroundStyle(isPicked(p) ? theme.background : theme.primary)
                            }
                        }
                }
                Handle(name: "\(p.name) fade", value: fade.asDuration, at: CGPoint(x: x(Double(starts[i] + fade)), y: 26 + Self.map + 10), range: width,
                       began: { model.hold(p) }, ended: model.release, step: { model.setFade(p, fade + $0 * 5) },
                       moved: { model.setFade(p, Int(($0 * Double(Schedule.length)).rounded()) - schedule.start(of: p, sun)) }) {
                    Circle().fill(isPicked(p) ? theme.primary : theme.secondary).frame(width: 8, height: 8)
                }
            }
            ForEach(0..<6) { i in
                let t = CGFloat(i) / 5
                Text(Schedule.minute(at: i * 240).asHour)
                    .font(.system(size: 11)).foregroundStyle(theme.secondary).fixedSize()
                    .frame(width: 60, alignment: i == 0 ? .leading : i == 5 ? .trailing : .center)
                    .offset(x: i == 0 ? 0 : i == 5 ? width - 60 : t * width - 30, y: 26 + Self.map + 22)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: width, height: Self.height, alignment: .topLeading)
        .coordinateSpace(.named("map"))
    }

    private func isPicked(_ p: Period) -> Bool { model.subject == .part(p) }

    /// Where the sun sets and rises, unless a handle is there.
    @ViewBuilder private func sunMark(_ minute: Int, _ name: String, _ starts: [Int]) -> some View {
        let t = (minute - 14 * 60 + 1440) % 1440
        if t < Schedule.length, starts.allSatisfy({ abs($0 - t) > 45 }) {
            Image(systemName: name.lowercased() + ".fill")
                .font(.system(size: 10)).foregroundStyle(theme.secondary)
                .frame(width: 20, height: 20)
                .offset(x: x(Double(t)) - 10, y: 3)
                .help("\(name), \(minute.asTime)")
                .accessibilityLabel(name).accessibilityValue(minute.asTime)
        }
    }

    /// Works out the picture once per schedule, since that takes longer than drawing it.
    private final class Painting {
        static let columns = 170, rows = 42
        private var known: (Schedule, Sun)?, picture: [RGB] = []

        func colors(_ schedule: Schedule, _ sun: Sun) -> [RGB] {
            if let known, known == (schedule, sun) { return picture }
            let white = 14, inks = (0..<Self.rows).map { row -> RGB in
                row < white ? RGB(1, 1, 1) : .hue(Double(row - white) / Double(Self.rows - white - 1) * 330)
            }
            picture = [RGB](repeating: RGB(0, 0, 0), count: Self.columns * Self.rows)
            var last: (look: Look, column: [RGB])?
            for i in 0..<Self.columns {
                let look = schedule.at((Double(i) + 0.5) / Double(Self.columns) * Double(Schedule.length), sun).look
                if last?.look != look { last = (look, look.paint(inks)) }
                for row in 0..<Self.rows { picture[row * Self.columns + i] = last!.column[row] }
            }
            known = (schedule, sun)
            return picture
        }
    }
}

extension Look {
    /// What colors look like on screen with this look.
    func paint(_ colors: [RGB]) -> [RGB] {
        let p = Pipeline(Appearance(position: position, shift: shift, white: white), tables: BackdropFilter.hasTables)
        let f = p.filter(), d = p.display
        return colors.map { let o = f($0); return RGB(o.r * d.r, o.g * d.g, o.b * d.b) }
    }
}

/// Something on the map that can be dragged sideways, or moved with the arrow keys.
private struct Handle<Knob: View>: View {
    let name: String, value: String
    let at: CGPoint, range: CGFloat
    let began: () -> Void, ended: () -> Void, step: (Int) -> Void, moved: (Double) -> Void
    @ViewBuilder let knob: Knob

    @Environment(\.theme) private var theme
    @State private var grab: CGFloat?
    @FocusState private var focused: Bool
    @State private var byKeyboard = false

    var body: some View {
        knob
            .scaleEffect(grab == nil ? 1 : 1.15)
            .animation(.snappy(duration: 0.15), value: grab == nil)
            .frame(width: 24, height: 24)
            .overlay(Circle().strokeBorder(theme.primary, lineWidth: 1.5).opacity(focused && byKeyboard ? 1 : 0))
            .contentShape(Circle())
            .focusable(interactions: .edit)
            .focused($focused)
            .focusEffectDisabled()
            .onChange(of: focused) { byKeyboard = NSApp.currentEvent?.type == .keyDown }
            .onMoveCommand { d in
                if d == .left { began(); step(-1); ended() }
                if d == .right { began(); step(1); ended() }
            }
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("map"))
                .onChanged { drag in
                    if grab == nil {
                        grab = at.x - drag.startLocation.x
                        began()
                    }
                    if abs(drag.translation.width) > 1 { moved((drag.location.x + grab!) / range) }
                }
                .onEnded { _ in
                    grab = nil
                    ended()
                })
            .onChange(of: value) { if grab != nil { Haptics.tick() } }
            .offset(x: at.x - 12, y: at.y - 12)
            .help("\(name): \(value)")
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityValue(value)
            .accessibilityAdjustableAction { began(); step($0 == .increment ? 1 : -1); ended() }
    }
}

extension Period {
    var name: String { rawValue.capitalized }
}

extension Int {
    private var date: Date { Calendar.current.date(bySettingHour: self / 60, minute: self % 60, second: 0, of: Date()) ?? Date() }
    /// Minutes after midnight in the user's own clock format.
    var asTime: String { date.formatted(date: .omitted, time: .shortened) }
    var asHour: String { date.formatted(.dateTime.hour()) }
    /// A length in minutes.
    var asDuration: String {
        self < 60 ? "\(self) min" : "\(self / 60) hr" + (self % 60 > 0 ? " \(self % 60) min" : "")
    }
}
