import Foundation

/// Warms colors the way Night Shift does, and carries on past it to pure red.
///
/// Turning down blue and green alone, like f.lux, leaves blue text nearly black. Night Shift also
/// moves light between the channels, following how the eye adapts to colored light (CAT02). Most of
/// that is red taking on light from green and blue, so blue text turns gray instead of dark. The
/// same formula keeps working for whites Night Shift can't reach, down to red alone.
struct Adaptation: Sendable {
    /// Rows are output red, green and blue; columns are the inputs. For light, not pixel values.
    private let r, g, b: SIMD3<Float>

    /// `position` is on the warmth control.
    init(_ position: Double) {
        let white = Spectrum.white(position)
        let light = [white.r, white.g, white.b].map { pow(Double($0), Self.gamma) }
        let from = Self.apply(Self.cones, [1, 1, 1]), to = Self.apply(Self.cones, light)
        let scale = zip(to, from).map { $0 / $1 }
        let scaled = zip(scale, Self.cones).map { k, row in row.map { $0 * k } }
        var m = Self.multiply(Self.inverse, scaled)
        // The formula gives almost none of blue's light to red. As blue itself fades that would make
        // pure blue vanish, so red gets a little more of it. Taken from red's own share, which
        // leaves grays as they are.
        m[0][2] += 0.05 * position
        m[0][0] -= 0.05 * position
        // Without the last rounding errors, which would show up as a trace of green or blue.
        let rows = zip(m, light).map { row, l in l == 0 ? SIMD3<Float>() : SIMD3(row.map { Float($0) }) }
        (r, g, b) = (rows[0], rows[1], rows[2])
    }

    /// Takes and returns pixel values. Some come out brighter than the display can show.
    func apply(_ c: SIMD3<Float>) -> SIMD3<Float> {
        let v = SIMD3(Self.decode(c.x), Self.decode(c.y), Self.decode(c.z))
        return SIMD3(Self.encode((r * v).sum()), Self.encode((g * v).sum()), Self.encode((b * v).sum()))
    }

    /// Only the blue that `apply` gives.
    func blue(_ c: SIMD3<Float>) -> Float {
        Self.encode((b * SIMD3(Self.decode(c.x), Self.decode(c.y), Self.decode(c.z))).sum())
    }

    private static let gamma = 2.2
    private static func decode(_ v: Float) -> Float { pow(max(0, v), Float(gamma)) }
    private static func encode(_ v: Float) -> Float { pow(max(0, v), Float(1 / gamma)) }

    /// Red, green and blue light to CAT02's cone responses, and back.
    private static let cones: [[Double]] = {
        let xyz = [[0.4124564, 0.3575761, 0.1804375], [0.2126729, 0.7151522, 0.0721750], [0.0193339, 0.1191920, 0.9503041]]
        let cat = [[0.7328, 0.4296, -0.1624], [-0.7036, 1.6975, 0.0061], [0.0030, 0.0136, 0.9834]]
        return multiply(cat, xyz)
    }()
    private static let inverse: [[Double]] = {
        let m = cones
        func minor(_ r: Int, _ c: Int) -> Double {
            let (a, b, x, y) = ((r + 1) % 3, (r + 2) % 3, (c + 1) % 3, (c + 2) % 3)
            return m[a][x] * m[b][y] - m[a][y] * m[b][x]
        }
        let det = (0..<3).reduce(0.0) { $0 + m[0][$1] * minor(0, $1) }
        return (0..<3).map { i in (0..<3).map { j in minor(j, i) / det } }
    }()
    private static func multiply(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        a.map { row in (0..<3).map { j in row[0] * b[0][j] + row[1] * b[1][j] + row[2] * b[2][j] } }
    }
    private static func apply(_ m: [[Double]], _ v: [Double]) -> [Double] {
        m.map { row in zip(row, v).reduce(0) { $0 + $1.0 * $1.1 } }
    }
}
