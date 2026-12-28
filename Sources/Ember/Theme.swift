import EmberCore
import SwiftUI

/// The panel's colors. The panel sits above the filter, so it puts its own colors through the same
/// change, minus the part the display does. That way it shows no blue when the screen has none. It is
/// always dark: it gets used at night.
struct Theme {
    /// Color space of the display the panel is on.
    static var displaySpace = NSColorSpace.displayP3

    /// What the filter does to a color.
    private let filter: (RGB) -> RGB
    private let display: RGB
    /// 0 up to candlelight, 1 at pure red.
    private let redness: Float

    init(_ shown: Appearance) {
        var look = shown
        look.flip = 0
        let pipeline = Pipeline(look, tables: BackdropFilter.hasTables)
        (filter, display) = (pipeline.filter(), pipeline.display)
        redness = Float(max(0, (shown.position - Spectrum.candlelight) / (1 - Spectrum.candlelight)))
    }

    /// A color as it is, as far as the screen can show it now. Close to pure red there's little left to
    /// tell colors apart by, so there they get filtered, which turns the difference into lightness.
    private func plain(_ c: RGB) -> RGB {
        let o = redness > 0 ? filter(c) : c
        func mix(_ v: Float, _ d: Float, _ o: Float) -> Float {
            let direct = d > 0.001 ? min(1, v / d) : 0
            return direct + (o - direct) * redness
        }
        return RGB(mix(c.r, display.r, o.r), mix(c.g, display.g, o.g), mix(c.b, display.b, o.b))
    }

    func color(_ r: Double, _ g: Double, _ b: Double) -> Color {
        let c = filter(RGB(Float(r), Float(g), Float(b)))
        // In the display's own color space nothing gets converted, so zero blue stays zero.
        let parts = [CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), 1]
        return Color(nsColor: NSColor(colorSpace: Self.displaySpace, components: parts, count: 4))
    }
    private func gray(_ v: Double) -> Color { color(v, v, v) }

    var primary: Color { gray(0.94) }
    var secondary: Color { gray(0.68) }
    var background: Color { color(0.078, 0.071, 0.067) }
    /// The card with the sliders.
    var card: Color { color(0.129, 0.118, 0.11) }
    var tile: Color { color(0.135, 0.127, 0.121) }
    var control: Color { color(0.23, 0.21, 0.2) }
    var line: Color { color(0.19, 0.18, 0.175) }

    /// A picture of `width` by `height` colors, such as what the screen will look like at some time.
    func picture(_ width: Int, _ height: Int, _ colors: [RGB]) -> CGImage? {
        var bytes = [UInt8]()
        bytes.reserveCapacity(colors.count * 4)
        for c in colors {
            let o = plain(c)
            for v in [o.r, o.g, o.b] { bytes.append(UInt8(v * 255 + 0.5)) }
            bytes.append(255)
        }
        guard let space = Self.displaySpace.cgColorSpace, let data = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: data,
                       decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

/// A painted strip or map.
struct Picture: View {
    let width: Int, height: Int, colors: [RGB]
    @Environment(\.theme) private var theme

    var body: some View {
        if let image = theme.picture(width, height, colors) {
            Image(decorative: image, scale: 1).resizable()
        }
    }

    /// One row, from a function of 0 to 1.
    static func strip(_ color: (Double) -> RGB) -> Picture {
        Picture(width: 120, height: 1, colors: (0..<120).map { color(Double($0) / 119) })
    }
}

extension RGB {
    /// A strong color by hue in degrees, not quite pure, like most colors on screen.
    static func hue(_ h: Double, saturation: Double = 0.9) -> RGB {
        func level(_ n: Double) -> Float {
            let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
            return Float(1 - saturation * max(0, min(k, 4 - k, 1)))
        }
        return RGB(level(5), level(3), level(1))
    }
}

private struct ThemeKey: EnvironmentKey {
    static let defaultValue = Theme(Appearance())
}
extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}
