/// Turns an appearance into the filters the window server runs on every pixel, and the gains the
/// display applies after them.
///
/// The display also colors what the filters can't reach: the mouse pointer and the lock screen. So
/// it does as much of the warming as it can without holding back any color, and the filters make up
/// the difference.
///
/// `base` flips light to dark. With the blue light filter on, `tint` moves all colors into the
/// red-yellow range and is laid over the unfiltered screen, more or less opaque depending on the
/// filter's strength. `finish` then makes use of the display's full range.
public struct Pipeline: Equatable, Sendable {
    public var base: [ColorMatrix] = []
    public var tint: [ColorMatrix] = []
    /// Opacity of `tint`.
    public var strength: Float = 0
    public var finish: [ColorMatrix] = []
    /// Multipliers for red, green and blue in the display's gamma tables.
    public var display = RGB(1, 1, 1)

    /// How much each input channel adds to perceived lightness. Blue counts for more than its
    /// true luminance (about 0.07), which is what keeps blue text readable.
    static let wr: Float = 0.35, wg: Float = 0.40, wb: Float = 0.25

    public init(_ a: Appearance) {
        let (wr, wg, wb) = (Self.wr, Self.wg, Self.wb)

        if a.flip > 0 {
            // At 1 this is c + 1 - 2Y: it flips lightness but keeps hue, so red stays red.
            let f = Float(a.flip)
            base.append(ColorMatrix(
                r: [1 - 2 * f * wr, -2 * f * wg, -2 * f * wb, f],
                g: [-2 * f * wr, 1 - 2 * f * wg, -2 * f * wb, f],
                b: [-2 * f * wr, -2 * f * wg, 1 - 2 * f * wb, f]))
        }

        let warm = Spectrum.white(a.position)
        display = warm
        strength = Float(a.block)
        // Plain warming needs no filter at all.
        guard strength > 0 else { return }

        // Stage 1 splits a color into lightness, "coolness" and "warmth". Grays have neither;
        // clamping at 0 leaves only one of the two for any other color, and neither can
        // exceed lightness.
        let cool = wg + wb
        var split = ColorMatrix(
            r: [wr, wg, wb, 0],
            g: [-cool, wg, wb, 0],
            b: [wr, -wr * wg / cool, -wr * wb / cool, 0])

        // Stage 2 rebuilds it: red carries lightness, green / red sets the hue. Grays sit at
        // `mid`, cool colors move toward yellow and warm ones toward red. Blue is always 0.
        let range = Self.hueRange(a)
        let rebuild = ColorMatrix(
            r: [1, 0, 0, 0],
            g: [range.mid, range.high - range.mid, range.low - range.mid, 0],
            b: [0, 0, 0, 0])

        // The most green a filtered color can have. Extremes are at the corners of the color cube.
        let corners: [RGB] = (0..<8).map { (i: Int) -> RGB in
            RGB(i & 1 > 0 ? 1 : 0, i & 2 > 0 ? 1 : 0, i & 4 > 0 ? 1 : 0)
        }
        let filtered = corners.map { rebuild.apply(split.apply($0)).g }
        let k = strength

        if k == 1 {
            display = RGB(1, filtered.max()!, 0)
            tint = [split, rebuild.scaled(1, Self.inverse(display.g), 1)]
            return
        }

        // The display would warm both halves of the mix alike, but only the unfiltered half needs
        // its green warmed. So that happens here, and `split` undoes it for the filtered half. Not
        // quite down to nothing, or there would be no green left to undo it from.
        let most = max(warm.g, filtered.max()!)
        let share = most > 0.001 ? max(0.1, warm.g / most) : 1
        if share < 1 {
            base.append(ColorMatrix(r: [1, 0, 0, 0], g: [0, share, 0, 0], b: [0, 0, 1, 0]))
            for row in [1, 6, 11] { split.m[row] /= share }
        }
        tint = [split, rebuild.scaled(1, Self.inverse(most), 1)]

        let unfiltered = (1 - k) * share * most
        let green: Float = zip(corners, filtered).map { (c: RGB, f: Float) -> Float in unfiltered * c.g + k * f }.max()!
        display = RGB(1, green, (1 - k) * warm.b)
        // Near pure red `share` lets a little too much green through. Taking it back according to red
        // is exact for grays and close for other colors.
        let extra = (1 - k) * (share * most - warm.g)
        finish = [ColorMatrix(r: [1, 0, 0, 0], g: [-extra * Self.inverse(green), most * Self.inverse(green), 0, 0],
                              b: [0, 0, display.b > 0.001 ? 1 / (1 - k) : 0, 0])]
    }

    private static func inverse(_ v: Float) -> Float { v > 0.001 ? 1 / v : 1 }

    /// Green / red ratios that colors span with blue blocked, and where white and gray sit.
    public static func hueRange(_ a: Appearance) -> (low: Float, mid: Float, high: Float) {
        let mid = Float(Spectrum.blockedHue(a.position)), h = Float(a.hues)
        return (mid * (1 - h), mid, mid + (Float(Spectrum.gold) - mid) * h)
    }

    /// CPU version of what the window server does.
    public func filter(_ c: RGB) -> RGB {
        let under = base.reduce(c) { $1.apply($0) }, over = tint.reduce(under) { $1.apply($0) }
        func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * strength }
        return finish.reduce(RGB(mix(under.r, over.r), mix(under.g, over.g), mix(under.b, over.b))) { $1.apply($0) }
    }

    /// The color that ends up on screen.
    public func apply(_ c: RGB) -> RGB {
        let o = filter(c)
        return RGB(o.r * display.r, o.g * display.g, o.b * display.b)
    }
}
