import Foundation

/// Moves blue light into colors the screen can still show.
///
/// Without blue, only red and green light are left, so hues have to share. Reds, yellows and greens
/// stay close to where they are. Going on around the color wheel, cyan, blue and purple come back
/// through olive, bronze and rust: the same hues as on the way out, but darker. That keeps
/// neighbors like green and blue apart, where squeezing all hues into one strip would blend them.
struct Shift: Sendable {
    /// Hue in degrees, then what a pure color becomes halfway and at full shift.
    private static let stops: [(hue: Float, half: SIMD3<Float>, full: SIMD3<Float>)] = [
        (0, [1, 0, 0], [1, 0, 0]),
        (30, [1, 0.48, 0], [1, 0.42, 0]),
        (60, [1, 0.95, 0], [1, 0.84, 0]),
        (120, [0.05, 1, 0], [0.12, 0.95, 0]),
        (180, [0.25, 0.88, 0.5], [0.42, 0.76, 0]),
        (210, [0.28, 0.58, 0.5], [0.58, 0.62, 0]),
        (240, [0.4, 0.24, 0.5], [0.7, 0.47, 0]),
        (275, [0.7, 0.18, 0.48], [0.6, 0.17, 0]),
        (310, [0.92, 0.16, 0.42], [0.8, 0.07, 0]),
        (360, [1, 0, 0], [1, 0, 0]),
    ]

    /// What pure colors become, per degree of hue.
    let pure: [SIMD3<Float>]
    /// What white becomes, before warming.
    let white: SIMD3<Float>

    /// `position` is the warmth. Gold needs less green while whites are still cool.
    init(_ amount: Double, position: Double) {
        let a = Float(amount)
        white = [1, 1 - 0.2 * a * Float(max(0, 1 - 2 * position)), 1 - a]
        pure = (0...360).map { degree in
            let h = Float(degree), i = Self.stops.lastIndex { $0.hue <= h && $0.hue < 360 }!
            let (lo, hi) = (Self.stops[i], Self.stops[i + 1]), t = (h - lo.hue) / (hi.hue - lo.hue)
            func mix(_ x: SIMD3<Float>, _ y: SIMD3<Float>, _ k: Float) -> SIMD3<Float> { x + (y - x) * k }
            let half = mix(lo.half, hi.half, t)
            return a < 0.5 ? mix(Self.wheel(h), half, a * 2) : mix(half, mix(lo.full, hi.full, t), a * 2 - 1)
        }
    }

    private static func wheel(_ h: Float) -> SIMD3<Float> {
        func level(_ n: Float) -> Float {
            let k = (n + h / 60).truncatingRemainder(dividingBy: 6)
            return 1 - max(0, min(k, 4 - k, 1))
        }
        return [level(5), level(3), level(1)]
    }

    /// `pure` is passed in because sharing an array between cores is slow.
    @inline(__always)
    static func apply(_ c: RGB, pure: UnsafePointer<SIMD3<Float>>, white: SIMD3<Float>) -> SIMD3<Float> {
        let top = max(c.r, c.g, c.b), chroma = top - min(c.r, c.g, c.b)
        guard chroma > 0 else { return white * top }
        var h = top == c.r ? (c.g - c.b) / chroma : top == c.g ? (c.b - c.r) / chroma + 2 : (c.r - c.g) / chroma + 4
        if h < 0 { h += 6 }
        let at = h * 60, i = min(359, Int(at)), t = at - Float(i)
        return white * (top - chroma) + (pure[i] + (pure[i + 1] - pure[i]) * t) * chroma
    }
}
