/// Turns an appearance into the filters the window server runs on every pixel, and the gains the
/// display applies after them.
///
/// The display also colors what the filters can't reach: the mouse pointer and the lock screen. So
/// it does as much of the warming as it can without holding back any color, and the filters make up
/// the difference.
///
/// `base` flips light to dark and warms. With blue blocked, `tint` instead moves all colors
/// into the red-yellow range, which decides the warmth as well.
public struct Pipeline: Equatable, Sendable {
    public var base: [ColorMatrix] = []
    public var tint: [ColorMatrix] = []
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

        let block = Float(a.block)
        let warm = Spectrum.white(a.position)
        // Warming hands over to the tint as blocking fades in.
        let gains = RGB(1, warm.g + (1 - warm.g) * block, warm.b + (1 - warm.b) * block)
        guard block > 0 else {
            // Plain warming needs no filter at all.
            display = gains
            return
        }
        let warming = ColorMatrix(r: [1, 0, 0, 0], g: [0, gains.g, 0, 0], b: [0, 0, gains.b, 0])
        defer {
            // Nothing on screen gets brighter than this in each channel. Colors reach their
            // extremes at the corners of the color cube.
            var most = RGB(0, 0, 0)
            for i in 0..<8 {
                let corner = RGB(Float(i & 1), Float(i >> 1 & 1), Float(i >> 2))
                let out = ([warming] + tint).reduce(corner) { $1.apply($0) }
                most = RGB(max(most.r, out.r), max(most.g, out.g), max(most.b, out.b))
            }
            display = most
            func undo(_ v: Float) -> Float { v > 0.001 ? 1 / v : 1 }
            tint[1] = tint[1].scaled(undo(most.r), undo(most.g), undo(most.b))
        }
        if block < 1 { base.append(warming) }

        // Stage 1 splits a color into lightness, "coolness" and "warmth". Grays have neither;
        // clamping at 0 leaves only one of the two for any other color, and neither can
        // exceed lightness.
        let cool = wg + wb
        let split = ColorMatrix(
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
        guard block < 1 else {
            tint = [split, rebuild]
            return
        }

        // Halfway through a fade: blend both stages with "no change", then correct each channel so
        // that white follows a straight path from one color to the other.
        let first = split.faded(block), second = rebuild.faded(block)
        let now = second.apply(first.apply(gains)), goal = Spectrum.white(a.position, block: a.block)
        func fix(_ now: Float, _ goal: Float) -> Float { now > 0.001 ? goal / now : 1 }
        tint = [first, second.scaled(fix(now.r, goal.r), fix(now.g, goal.g), fix(now.b, goal.b))]
    }

    /// Green / red ratios that colors span with blue blocked, and where white and gray sit.
    public static func hueRange(_ a: Appearance) -> (low: Float, mid: Float, high: Float) {
        let mid = Float(Spectrum.blockedHue(a.position)), h = Float(a.hues)
        return (mid * (1 - h), mid, mid + (Float(Spectrum.gold) - mid) * h)
    }

    /// CPU version of what the window server does.
    public func filter(_ c: RGB) -> RGB { (base + tint).reduce(c) { $1.apply($0) } }

    /// The color that ends up on screen.
    public func apply(_ c: RGB) -> RGB {
        let o = filter(c)
        return RGB(o.r * display.r, o.g * display.g, o.b * display.b)
    }
}
