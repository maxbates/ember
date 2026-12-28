import Foundation

/// What the three sliders set.
public struct Look: Codable, Equatable, Sendable {
    /// Warmth, as a position on `Spectrum`.
    public var position: Double
    /// How much blue light is moved into other colors, from 0 to 1.
    public var shift: Double
    /// How bright white is.
    public var white: Double
    public static let whiteRange = 0.6...1.0

    public init(_ position: Double = 0, shift: Double = 0, white: Double = 1) {
        (self.position, self.shift, self.white) = (position, shift, white)
    }

    public static let daylight = Look()
    public var changesColor: Bool { self != .daylight }

    public func mixed(with o: Look, _ k: Double) -> Look {
        func mix(_ a: Double, _ b: Double) -> Double { a + (b - a) * k }
        return Look(mix(position, o.position), shift: mix(shift, o.shift), white: mix(white, o.white))
    }
}
