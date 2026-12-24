import EmberCore
import SwiftUI

/// A letter from the keyboard. Lights up while Control-Option-Command is held.
struct KeyCap: View {
    let shortcut: Shortcut
    @Environment(\.theme) private var theme
    @Environment(\.shortcutKeysHeld) private var held

    private let lit: Bool

    init(_ shortcut: Shortcut, active: Bool = false) {
        self.shortcut = shortcut
        lit = active
    }

    var body: some View {
        Text(shortcut.key)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .foregroundStyle(held || lit ? theme.background : theme.secondary)
            .frame(width: 17, height: 17)
            .background(held || lit ? theme.primary : theme.raised, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .accessibilityHidden(true)
    }
}

private struct HeldKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var shortcutKeysHeld: Bool {
        get { self[HeldKey.self] }
        set { self[HeldKey.self] = newValue }
    }
}

/// A horizontal slider with a painted track.
struct TrackSlider<Track: View>: View {
    let name: String
    let valueText: String
    /// 0 to 1, left to right.
    let value: Double
    var height: CGFloat = 22
    let set: (Double) -> Void
    @ViewBuilder let track: Track

    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @FocusState private var focused: Bool
    /// Only show the focus outline to someone moving around with the keyboard.
    @State private var byKeyboard = false
    @State private var grabOffset: CGFloat?

    var body: some View {
        GeometryReader { geo in
            let span = geo.size.width - height
            ZStack(alignment: .leading) {
                track.clipShape(Capsule())
                Circle()
                    .fill(theme.background)
                    .overlay(Circle().strokeBorder(theme.primary, lineWidth: height > 24 ? 3 : 2.5))
                    .padding(2)
                    .frame(width: height, height: height)
                    .scaleEffect(grabOffset == nil ? 1 : 1.06)
                    .offset(x: value * span)
            }
            .contentShape(Capsule())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let thumb = value * span + height / 2
                    if grabOffset == nil {
                        // Grabbing the thumb off-center doesn't move it; clicking the track does.
                        let d = drag.startLocation.x - thumb
                        grabOffset = abs(d) <= height / 2 ? d : 0
                    }
                    let v = min(1, max(0, (drag.location.x - grabOffset! - height / 2) / span))
                    if v != value { set(v) }
                }
                .onEnded { _ in grabOffset = nil })
        }
        .frame(height: height)
        .overlay(Capsule().strokeBorder(theme.primary, lineWidth: 1.5).padding(-4).opacity(focused && byKeyboard ? 1 : 0))
        .onChange(of: focused) { byKeyboard = NSApp.currentEvent?.type == .keyDown }
        .opacity(isEnabled ? 1 : 0.35)
        .focusable(isEnabled, interactions: .edit)
        .focused($focused)
        .focusEffectDisabled()
        .onMoveCommand { direction in
            if direction == .left { set(max(0, value - 0.04)) }
            if direction == .right { set(min(1, value + 0.04)) }
        }
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { set(min(1, max(0, value + ($0 == .increment ? 0.05 : -0.05)))) }
    }
}

struct Switch: View {
    let title: String
    let isOn: Bool
    var shortcut: Shortcut?
    let action: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).foregroundStyle(theme.primary)
                if let shortcut { KeyCap(shortcut) }
                Spacer()
                Capsule()
                    .fill(isOn ? theme.primary : theme.line)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? theme.background : theme.secondary).padding(3)
                    }
                    .animation(.snappy(duration: 0.2), value: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButton())
        .opacity(isEnabled ? 1 : 0.35)
        .accessibilityRepresentation { Toggle(title, isOn: Binding(get: { isOn }, set: { _ in action() })) }
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.theme) private var theme
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.primary, lineWidth: 1.5)
                .padding(-4).opacity(isFocused ? 1 : 0))
            .focusEffectDisabled()
    }
}

enum Haptics {
    static func tick() { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }
}
