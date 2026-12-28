import Foundation

/// Everything that decides how the screen looks at one instant. Values in between are valid,
/// so any change can be animated.
public struct Appearance: Equatable, Sendable {
    public var position: Double
    /// How much blue light is moved into other colors: 1 leaves none, 0 only warms.
    public var shift: Double
    /// How bright white is. Darker tones change less, so this lowers contrast.
    public var white: Double
    /// 0 leaves light screens alone, 1 flips them to dark.
    public var flip: Double

    public init(position: Double = 0, shift: Double = 0, white: Double = 1, flip: Double = 0) {
        (self.position, self.shift, self.white, self.flip) = (position, shift, white, flip)
    }

    public var changesNothing: Bool { position == 0 && shift == 0 && white == 1 && flip == 0 }

    /// Close enough to jump to without anyone seeing it.
    public func isNear(_ o: Appearance) -> Bool {
        abs(position - o.position) < 0.01 && abs(shift - o.shift) < 0.02 && abs(white - o.white) < 0.01 && flip == o.flip
    }

    /// One animation frame. `time` is roughly how long most of the change takes.
    public func eased(toward target: Appearance, elapsed: Double, time: Double) -> Appearance {
        let k = time <= 0 ? 1 : 1 - exp(-3 * elapsed / time)
        func ease(_ a: Double, _ b: Double) -> Double { abs(b - a) < 0.002 ? b : a + (b - a) * k }
        return Appearance(position: ease(position, target.position), shift: ease(shift, target.shift),
                          white: ease(white, target.white), flip: ease(flip, target.flip))
    }
}
