import Foundation

/// The warmth control: 0 is daylight (no change), 1 is pure red. This is the color white takes.
///
/// Up to `candlelight` it lowers the color temperature, like Night Shift, down to 1900K, where the
/// light has no blue left. Past that, green fades until only red remains.
public enum Spectrum {
    public static let candlelight = 0.5
    private static let warmest = 1900.0

    /// Equal red and green is yellow only next to blue. With no blue on screen it looks lime, and
    /// this gold is what reads as yellow.
    public static let gold = 0.72

    public static func kelvin(_ p: Double) -> Double {
        // Evenly spaced in 1/T, which is close to how the eye judges warmth.
        let t = min(1, max(0, p / candlelight))
        return 1 / (1 / Warmth.neutral + t * (1 / warmest - 1 / Warmth.neutral))
    }

    public static func position(kelvin: Double) -> Double {
        let k = min(Warmth.neutral, max(warmest, kelvin))
        return (1 / k - 1 / Warmth.neutral) / (1 / warmest - 1 / Warmth.neutral) * candlelight
    }

    private static let joinHue = Double(Warmth.gains(warmest).g)

    /// Green / red ratio of white while blue is blocked: gold at daylight, then the same as the
    /// light itself from candlelight on.
    public static func blockedHue(_ p: Double) -> Double {
        if p < candlelight { return gold + (joinHue - gold) * max(0, p / candlelight) }
        return joinHue * (1 - min(1, (p - candlelight) / (1 - candlelight)))
    }

    public static func position(blockedHue: Double) -> Double {
        1 - min(1, blockedHue / joinHue) * (1 - candlelight)
    }

    /// What white looks like at this position. `block` is 1 with blue blocked, 0 without.
    public static func white(_ p: Double, block: Double = 0) -> RGB {
        let hue = Float(blockedHue(p)), k = Float(block)
        let light = p > candlelight ? RGB(1, hue, 0) : Warmth.gains(kelvin(p))
        return RGB(1, light.g + (hue - light.g) * k, light.b * (1 - k))
    }

    public static func name(_ p: Double, blocked: Bool = false) -> String {
        if blocked || p > candlelight {
            let hue = blockedHue(p)
            return hue > 0.6 ? "Gold" : hue > 0.36 ? "Amber" : hue > 0.14 ? "Firelight" : "Ember"
        }
        return switch kelvin(p) {
        case 6000...: "Daylight"
        case 4300...: "Sunlight"
        case 3000...: "Lamplight"
        default: "Candlelight"
        }
    }
}
