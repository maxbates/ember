import Foundation

/// Settings as versions 1.0 to 3.x saved them.
struct OldSettings: Decodable {
    struct Look: Decodable {
        var position = 0.0, blocksBlue = false

        init(position: Double = 0, blocksBlue: Bool = false) { (self.position, self.blocksBlue) = (position, blocksBlue) }

        enum CodingKeys: CodingKey { case position, blocksBlue }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            position = try c.decode(Double.self, forKey: .position)
            // Up to version 2.3, blocking switched on by itself at candlelight.
            blocksBlue = try c.decodeIfPresent(Bool.self, forKey: .blocksBlue) ?? (position > Spectrum.candlelight)
        }
    }
    struct Point: Decodable { var minute: Int, look: Look }
    struct Schedule: Decodable {
        var enabled = false
        var day = Point(minute: 7 * 60, look: Look())
        var evening = Point(minute: 19 * 60, look: Look(position: Spectrum.position(kelvin: 3400)))
        var night = Point(minute: 22 * 60, look: Look(position: 1, blocksBlue: true))
    }
    struct Points: Decodable { var ember = 1.0, red = 0.75, yellow = Spectrum.position(kelvin: 2700) }

    var isOn = true, manual = Look(position: 1, blocksBlue: true), schedule = Schedule(), points = Points()
    var filterStrength = 1.0, invert = InvertMode.auto

    private enum Key: String, CodingKey {
        case isOn, manual, schedule, points, filterStrength, invert
        case lastEmber, lastWarm
        case enabled, mode, temperature, rangeLow, rangeHigh, neutral
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func number(_ key: Key, _ fallback: Double) throws -> Double { try c.decodeIfPresent(Double.self, forKey: key) ?? fallback }
        invert = try c.decodeIfPresent(InvertMode.self, forKey: .invert) ?? .auto
        guard c.contains(.manual) else {
            try loadFirstVersions(c, number)
            return
        }

        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? true
        manual = try c.decode(Look.self, forKey: .manual)
        schedule = try c.decodeIfPresent(Schedule.self, forKey: .schedule) ?? schedule
        filterStrength = try number(.filterStrength, 1)
        if let p = try c.decodeIfPresent(Points.self, forKey: .points) {
            points = p
        } else {
            // Before version 2.4, the shortcuts returned to the last color used.
            adopt(ember: try number(.lastEmber, 1), warm: try number(.lastWarm, points.yellow))
        }
    }

    /// One remembered red becomes the lighter of the two red points, unless it was nearly pure red.
    private mutating func adopt(ember: Double, warm: Double) {
        if ember > 0.925 { points.ember = ember } else { points.red = ember }
        points.yellow = warm
    }

    /// Versions 1.0 and 1.1 had separate Warm and Red modes.
    private mutating func loadFirstVersions(_ c: KeyedDecodingContainer<Key>, _ number: (Key, Double) throws -> Double) throws {
        struct Old: Decodable {
            struct Point: Decodable { var minute: Int; var mode: String?; var temperature: Double }
            var enabled: Bool, day: Point, evening: Point, night: Point
        }
        let low = try number(.rangeLow, 0), high = try number(.rangeHigh, 0.6)
        let ember = Look(position: Spectrum.position(blockedHue: low + (high - low) * (try number(.neutral, 0))), blocksBlue: true)
        let warm = Look(position: Spectrum.position(kelvin: try number(.temperature, 2700)))
        adopt(ember: ember.position, warm: warm.position)
        manual = try c.decodeIfPresent(String.self, forKey: .mode) != "warm" ? ember : warm
        isOn = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        guard let old = try c.decodeIfPresent(Old.self, forKey: .schedule) else {
            schedule.night.look = ember
            return
        }
        func point(_ p: Old.Point) -> Point {
            Point(minute: p.minute, look: p.mode == "red" ? ember : p.mode == "warm" ? Look(position: Spectrum.position(kelvin: p.temperature)) : Look())
        }
        schedule = Schedule(enabled: old.enabled, day: point(old.day), evening: point(old.evening), night: point(old.night))
    }
}
