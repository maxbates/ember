import EmberCore
import SwiftUI

/// The panel's colors. The panel sits above the filter, so it shifts its own colors along with
/// the screen, minus the part the display does. It has no blue when the screen has none. It is always dark: it gets used at night.
struct Theme {
    /// Color space of the display the panel is on.
    static var displaySpace = NSColorSpace.displayP3

    private let look: Appearance
    private let pipeline: Pipeline

    init(_ shown: Appearance) {
        look = Appearance(position: shown.position, hues: shown.hues, block: shown.block)
        pipeline = Pipeline(look)
        ember = min(1, max(0, (shown.position - Spectrum.candlelight) / (1 - Spectrum.candlelight)))
    }

    /// 0 up to candlelight, 1 at pure red.
    private let ember: Double

    /// Neutral ink at a lightness from 0 to 1.
    func ink(_ lightness: Double) -> Color {
        // Red looks darker than white at the same value, so faint text needs a lift.
        let v = lightness < 0.3 ? lightness : lightness + (1 - lightness) * 0.45 * ember
        return color(pipeline.apply(RGB(Float(v), Float(v), Float(v))))
    }
    var primary: Color { ink(0.96) }
    var secondary: Color { ink(0.66) }
    var background: Color { ink(0.075) }
    var raised: Color { ink(0.14) }
    var line: Color { ink(0.2) }

    /// A color drawn the way the rest of the screen would show it, such as a point on the
    /// spectrum. Blocking blue makes reds dark; here they are lifted halfway back so the
    /// ring and color bar stay easy to read.
    func filtered(_ c: RGB, _ strength: Double = 1) -> Color {
        let out = pipeline.apply(c)
        let lift = out.r > 0 ? 1 + ((0.5 + 0.5 * out.r) / out.r - 1) * Float(look.block) : 1
        return color(RGB(out.r * lift, out.g * lift, out.b * lift), strength)
    }

    func spectrum(_ position: Double, block: Double = 0, _ strength: Double = 1) -> Color {
        filtered(Spectrum.white(position, block: block), strength)
    }

    /// What white looks like on screen right now.
    func light(_ strength: Double = 1) -> Color { asShown(Spectrum.white(look.position, block: look.block), strength) }

    /// A color that already is what the filter produces. Dimmed if that's as bright as it gets.
    func asShown(_ c: RGB, _ strength: Double = 1) -> Color {
        let d = pipeline.display
        return color(c, strength * Double(min(1, d.g / max(c.g, 0.001), d.r / max(c.r, 0.001))))
    }

    private func color(_ c: RGB, _ k: Double = 1) -> Color {
        let d = pipeline.display
        func undo(_ v: Float, _ gain: Float) -> CGFloat { gain > 0.001 ? min(1, CGFloat(max(0, v)) * CGFloat(k) / CGFloat(gain)) : 0 }
        // In the display's own color space nothing gets converted, so zero blue stays zero.
        let parts = [undo(c.r, d.r), undo(c.g, d.g), undo(c.b, d.b), 1]
        return Color(nsColor: NSColor(colorSpace: Self.displaySpace, components: parts, count: 4))
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(Appearance(position: 0))
}
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
