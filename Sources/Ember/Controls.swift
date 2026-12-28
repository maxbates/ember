import EmberCore
import SwiftUI

/// A letter from the keyboard. Lights up while Control-Option-Command is held.
struct KeyCap: View {
    private let symbol: String
    /// On a highlighted button, where the colors are the other way around.
    private let lit: Bool
    @Environment(\.theme) private var theme
    @Environment(\.shortcutKeysHeld) private var held

    init(_ shortcut: Shortcut, active: Bool = false) { (symbol, lit) = (shortcut.key, active) }
    init(symbol: String) { (self.symbol, lit) = (symbol, false) }

    var body: some View {
        Text(symbol)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(held != lit ? theme.background : lit ? theme.primary : theme.secondary)
            .frame(width: 18, height: 18)
            .background(!held ? .clear : lit ? theme.background : theme.primary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(held ? .clear : lit ? theme.background : theme.secondary, lineWidth: 0.75))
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
    var height: CGFloat = 24
    var step = 0.02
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
                    .fill(theme.primary)
                    .overlay(Circle().strokeBorder(theme.background, lineWidth: 2))
                    .padding(1)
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
            if direction == .left { set(max(0, value - step)) }
            if direction == .right { set(min(1, value + step)) }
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
    var isHeading = false
    let action: () -> Void

    var body: some View {
        Toggle(isOn: Binding(get: { isOn }, set: { _ in action() })) {
            HStack(spacing: 8) {
                Text(title).font(isHeading ? .system(size: 15, weight: .semibold) : nil)
                if let shortcut { KeyCap(shortcut) }
                Spacer(minLength: 0)
            }
        }
        .toggleStyle(Slide())
    }
}

struct Slide: ToggleStyle {
    @Environment(\.theme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        let isOn = configuration.isOn
        return Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 8) {
                configuration.label
                Capsule()
                    .fill(isOn ? theme.primary : theme.control)
                    .frame(width: 34, height: 20)
                    .overlay(alignment: isOn ? .trailing : .leading) {
                        Circle().fill(isOn ? theme.background : theme.secondary).padding(3)
                    }
                    .animation(.snappy(duration: 0.2), value: isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(QuietButton())
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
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
