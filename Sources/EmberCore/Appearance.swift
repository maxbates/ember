import Foundation

/// Everything that decides how the screen looks at one instant. Values in between are valid,
/// so any change can be animated.
public struct Appearance: Equatable, Sendable {
    public var position: Double
    /// 0 leaves light screens alone, 1 flips them to dark.
    public var flip: Double
    public var hues: Double
    /// How much blue is filtered out: 1 is all of it, 0 only warms colors.
    public var block: Double

    public init(position: Double, flip: Double = 0, hues: Double = 0.6,
                block: Double = 0) {
        (self.position, self.flip) = (position, flip)
        (self.hues, self.block) = (hues, block)
    }

    public var changesNothing: Bool { position == 0 && flip == 0 && block == 0 }

    /// One animation frame. `time` is roughly how long most of the change takes.
    public func eased(toward target: Appearance, elapsed: Double, time: Double) -> Appearance {
        let k = time <= 0 ? 1 : 1 - exp(-3 * elapsed / time)
        func ease(_ a: Double, _ b: Double) -> Double { abs(b - a) < 0.002 ? b : a + (b - a) * k }
        return Appearance(position: ease(position, target.position),
                          flip: ease(flip, target.flip), hues: ease(hues, target.hues),
                          block: ease(block, target.block))
    }
}
