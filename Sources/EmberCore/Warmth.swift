import Foundation

/// Color temperature to channel gains, the way Night Shift and f.lux warm a screen.
public enum Warmth {
    /// Leaves colors unchanged.
    public static let neutral = 6500.0

    /// Multipliers for the red, green and blue values that turn white into the glow of an
    /// object at this temperature. Matched to what f.lux sends to the display.
    public static func gains(_ kelvin: Double) -> RGB {
        let glow = linearSRGB(kelvin), white = linearSRGB(neutral)
        let ratio = zip(glow, white).map { max(0, $0 / $1) }
        let peak = ratio.max()!
        // Pixel values are gamma-encoded, so the light ratio has to be encoded as well.
        let g = ratio.map { pow($0 / peak, 1 / 2.2) }
        // f.lux sits a touch to the pink side of a pure black body, which keeps yellows from
        // looking green. Eased in so that neutral stays neutral.
        let pink = 1 - 0.014 * min(1, max(0, (neutral - kelvin) / 600))
        return RGB(Float(g[0]), Float(g[1] * pink), Float(g[2]))
    }

    /// Black-body spectrum seen through the CIE 1931 observer, in linear sRGB. The primaries matter:
    /// using the display's own wider ones gives visibly greener yellows.
    private static func linearSRGB(_ kelvin: Double) -> [Double] {
        var x = 0.0, y = 0.0, z = 0.0
        for nm in stride(from: 380.0, through: 780, by: 5) {
            let power = pow(nm / 560, -5) / (exp(1.4388e7 / (nm * kelvin)) - 1)
            // Curve fits from Wyman, Sloan and Shirley, 2013.
            func lobe(_ height: Double, _ center: Double, _ left: Double, _ right: Double) -> Double {
                let t = (nm - center) * (nm < center ? left : right)
                return height * exp(-0.5 * t * t)
            }
            x += power * (lobe(0.362, 442.0, 0.0624, 0.0374) + lobe(1.056, 599.8, 0.0264, 0.0323)
                + lobe(-0.065, 501.1, 0.0490, 0.0382))
            y += power * (lobe(0.821, 568.8, 0.0213, 0.0247) + lobe(0.286, 530.9, 0.0613, 0.0322))
            z += power * (lobe(1.217, 437.0, 0.0845, 0.0278) + lobe(0.681, 459.0, 0.0385, 0.0725))
        }
        return [
            (3.2406 * x - 1.5372 * y - 0.4986 * z) / y,
            (-0.9689 * x + 1.8758 * y + 0.0415 * z) / y,
            (0.0557 * x - 0.2040 * y + 1.0570 * z) / y,
        ]
    }
}
