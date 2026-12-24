/// A 4x5 row-major matrix: each output channel is a mix of input R, G, B, A plus a constant.
/// Same memory layout as Core Animation's CAColorMatrix.
public struct ColorMatrix: Equatable, Sendable {
    public var m: [Float]

    public init(r: [Float], g: [Float], b: [Float]) {
        precondition(r.count == 4 && g.count == 4 && b.count == 4, "rows are [r, g, b, constant]")
        func row(_ v: [Float]) -> [Float] { [v[0], v[1], v[2], 0, v[3]] }
        m = row(r) + row(g) + row(b) + [0, 0, 0, 1, 0]
    }

    /// Part of the way from "no change" to this matrix.
    func faded(_ k: Float) -> ColorMatrix {
        let same = ColorMatrix(r: [1, 0, 0, 0], g: [0, 1, 0, 0], b: [0, 0, 1, 0])
        var out = self
        out.m = zip(same.m, m).map { $0 + ($1 - $0) * k }
        return out
    }

    /// Multiplies the output channels.
    func scaled(_ r: Float, _ g: Float, _ b: Float) -> ColorMatrix {
        var out = self
        for i in 0..<5 { out.m[i] *= r; out.m[5 + i] *= g; out.m[10 + i] *= b }
        return out
    }

    /// The result is clamped to 0...1, as `BackdropFilter` makes the window server do.
    public func apply(_ c: RGB) -> RGB {
        func out(_ i: Int) -> Float {
            min(1, max(0, m[i] * c.r + m[i + 1] * c.g + m[i + 2] * c.b + m[i + 4]))
        }
        return RGB(out(0), out(5), out(10))
    }
}

public struct RGB: Equatable, Sendable {
    public var r, g, b: Float
    public init(_ r: Float, _ g: Float, _ b: Float) { (self.r, self.g, self.b) = (r, g, b) }
}
