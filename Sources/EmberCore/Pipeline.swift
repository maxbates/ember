import Foundation

/// Turns an appearance into the filters the window server runs on every pixel, and the gains the
/// display applies after them.
///
/// The display also colors what the filters can't reach: the mouse pointer and the lock screen. So
/// it takes white all the way to the color it should have, and the filters do the rest. No color
/// is ever brighter than white in any channel, which is what makes that possible.
///
/// The filter is a color table: the result for a grid of colors, which the window server fills in
/// between. Versions of macOS without color tables get an approximation made of matrices, which
/// scales the channels and maps all colors to between red and gold. `base` flips light to dark,
/// `tint` does the mapping and is laid over the screen as strongly as asked, and `finish` then makes
/// use of the display's full range.
public struct Pipeline: Equatable, Sendable {
    public var base: [ColorMatrix] = []
    public var tint: [ColorMatrix] = []
    /// Opacity of `tint`.
    public var strength: Float = 0
    public var finish: [ColorMatrix] = []
    /// Multipliers for red, green and blue in the display's gamma tables. The color of white.
    public var display = RGB(1, 1, 1)

    /// Set when a color table does the work instead of the matrices.
    private var look: Appearance?
    public var usesTable: Bool { look != nil }
    /// True if only the display is needed.
    public var isEmpty: Bool { base.isEmpty && tint.isEmpty && !usesTable }

    /// How much each input channel adds to perceived lightness. Blue counts for more than its
    /// true luminance (about 0.07), which is what keeps blue text readable.
    static let wr: Float = 0.35, wg: Float = 0.40, wb: Float = 0.25

    public init(_ a: Appearance, tables: Bool = true) {
        guard !a.changesNothing else { return }
        if tables {
            look = a
            display = Mixer(a).display
        } else {
            useMatrices(a)
            let w = Float(a.white)
            display = RGB(display.r * w, display.g * w, display.b * w)
        }
    }

    /// Flips lightness but keeps hue, so red stays red: at 1 this is c + 1 - 2Y.
    private static func flip(_ amount: Double) -> ColorMatrix? {
        guard amount > 0 else { return nil }
        let f = Float(amount)
        return ColorMatrix(r: [1 - 2 * f * wr, -2 * f * wg, -2 * f * wb, f],
                           g: [-2 * f * wr, 1 - 2 * f * wg, -2 * f * wb, f],
                           b: [-2 * f * wr, -2 * f * wg, 1 - 2 * f * wb, f])
    }

    // MARK: Matrices

    private mutating func useMatrices(_ a: Appearance) {
        let (wr, wg, wb) = (Self.wr, Self.wg, Self.wb)
        base = Self.flip(a.flip).map { [$0] } ?? []
        let warm = Spectrum.white(a.position)
        display = warm
        strength = Float(a.shift)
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

    /// Green / red ratios that colors span, and where white and gray sit.
    static func hueRange(_ a: Appearance) -> (low: Float, mid: Float, high: Float) {
        let mid = Float(Spectrum.blockedHue(a.position)), spread: Float = 0.6
        return (mid * (1 - spread), mid, mid + (Float(Spectrum.gold) - mid) * spread)
    }

    /// CPU version of what the window server does, for one color after another.
    public func filter() -> (RGB) -> RGB {
        if let look {
            let mixer = Mixer(look)
            return { c in mixer.shift.pure.withUnsafeBufferPointer { mixer.color(c, pure: $0.baseAddress!) } }
        }
        return { c in
            let under = base.reduce(c) { $1.apply($0) }, over = tint.reduce(under) { $1.apply($0) }
            func mix(_ a: Float, _ b: Float) -> Float { a + (b - a) * strength }
            return finish.reduce(RGB(mix(under.r, over.r), mix(under.g, over.g), mix(under.b, over.b))) { $1.apply($0) }
        }
    }
    public func filter(_ c: RGB) -> RGB { filter()(c) }

    /// The color that ends up on screen.
    public func apply(_ c: RGB) -> RGB {
        let o = filter(c)
        return RGB(o.r * display.r, o.g * display.g, o.b * display.b)
    }

    // MARK: Color table

    /// Works out table entries: flip, move blue light, warm, then soften white.
    private struct Mixer: Sendable {
        let flip: Step?, shift: Shift, warm: Adaptation
        /// What white becomes, without and with the white level.
        let white: SIMD3<Float>, display: RGB
        /// Makes up for the light white loses with its blue.
        private let gain: Float, dim: Float
        /// How much of its blue every color keeps.
        private let blueKept: Float

        init(_ a: Appearance) {
            flip = Pipeline.flip(a.flip).map(Step.init)
            shift = Shift(a.shift, position: a.position)
            warm = Adaptation(a.position)
            blueKept = 1 - Float(a.shift)
            var w = warm.apply(shift.white)
            gain = 1 / w.x
            w *= gain
            w.z = warm.blue([1, 1, 1]) * blueKept
            white = w
            dim = 1 - Float(a.white)
            let d = white * Float(a.white)
            display = RGB(d.x, d.y, d.z)
        }

        @inline(__always)
        func color(_ c: RGB, pure: UnsafePointer<SIMD3<Float>>) -> RGB {
            let c = flip?.apply(c) ?? c
            var o = warm.apply(Shift.apply(c, pure: pure, white: shift.white)) * gain
            // Warming takes red and green away from blue. After the shift that would leave no blue at all
            // within the first part of the slider, so blue is warmed on its own and then turned down evenly.
            o.z = warm.blue([c.r, c.g, c.b]) * blueKept
            // Relative to white, where the display takes it from.
            func share(_ v: Float, _ w: Float) -> Float { w > 0.001 ? min(1, v / w) : 0 }
            var s = SIMD3(share(o.x, white.x), share(o.y, white.y), share(o.z, white.z))
            s *= (1 - dim * s.max()) / (1 - dim)
            return RGB(min(1, s.x), min(1, s.y), min(1, s.z))
        }
    }

    /// A matrix without the array, which would slow down the cores sharing it.
    private struct Step: Sendable {
        let r, g, b: SIMD4<Float>
        init(_ matrix: ColorMatrix) {
            let m = matrix.m
            func row(_ i: Int) -> SIMD4<Float> { SIMD4(m[i], m[i + 1], m[i + 2], m[i + 4]) }
            (r, g, b) = (row(0), row(5), row(10))
        }
        func apply(_ c: RGB) -> RGB {
            let v = SIMD4(c.r, c.g, c.b, 1)
            func out(_ row: SIMD4<Float>) -> Float { min(1, max(0, (row * v).sum())) }
            return RGB(out(r), out(g), out(b))
        }
    }

    public static let tableSize = 65

    /// Entries as red, green, blue, with red changing fastest and blue slowest. Nil without a table.
    public func table() -> [RGB]? {
        guard let look else { return nil }
        let mixer = Mixer(look), n = Self.tableSize
        // Animations need a new table every frame, so all cores help. Each writes its own block.
        struct Shared: @unchecked Sendable { let entries: UnsafeMutablePointer<RGB>, pure: UnsafePointer<SIMD3<Float>> }
        return [RGB](unsafeUninitializedCapacity: n * n * n) { buffer, count in
            mixer.shift.pure.withUnsafeBufferPointer { pure in
                let shared = Shared(entries: buffer.baseAddress!, pure: pure.baseAddress!)
                DispatchQueue.concurrentPerform(iterations: n) { b in
                    func level(_ i: Int) -> Float { Float(i) / Float(n - 1) }
                    for g in 0..<n { for r in 0..<n {
                        let c = mixer.color(RGB(level(r), level(g), level(b)), pure: shared.pure)
                        (shared.entries + (b * n + g) * n + r).initialize(to: c)
                    } }
                }
            }
            count = n * n * n
        }
    }
}
