import Foundation

/// Where to work out sunrise and sunset for.
public struct Place: Codable, Equatable, Sendable {
    public var latitude: Double, longitude: Double

    public init(latitude: Double, longitude: Double) { (self.latitude, self.longitude) = (latitude, longitude) }

    /// The main city of a time zone, from the list that comes with macOS. No permission needed, and
    /// usually right to within half an hour.
    public static func estimated(for zone: TimeZone, table: String? = try? String(contentsOfFile: "/usr/share/zoneinfo/zone.tab", encoding: .utf8)) -> Place {
        for line in (table ?? "").split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: "\t")
            if parts.count > 2, parts[2] == zone.identifier, let place = Place(iso6709: String(parts[1])) { return place }
        }
        // An older name for a zone, or one without a city.
        let now = Date(), standard = Double(zone.secondsFromGMT(for: now)) - zone.daylightSavingTimeOffset(for: now)
        return Place(latitude: 40, longitude: standard / 240)
    }

    /// Such as +340308-1181434: degrees, minutes and maybe seconds.
    init?(iso6709 s: String) {
        guard let split = s.dropFirst().firstIndex(where: { $0 == "+" || $0 == "-" }) else { return nil }
        func degrees(_ s: Substring, _ digits: Int) -> Double? {
            let n = s.dropFirst()
            guard let d = Double(n.prefix(digits)), let m = Double(n.dropFirst(digits).prefix(2)) else { return nil }
            let seconds = Double(n.dropFirst(digits + 2)) ?? 0
            return (d + m / 60 + seconds / 3600) * (s.hasPrefix("-") ? -1 : 1)
        }
        guard let a = degrees(s[..<split], 2), let b = degrees(s[split...], 3) else { return nil }
        self.init(latitude: a, longitude: b)
    }
}

/// Sunrise and sunset, in minutes after midnight on the clock.
public struct Sun: Equatable, Sendable {
    public var rise: Int, set: Int

    public init(rise: Int, set: Int) { (self.rise, self.set) = (rise, set) }

    /// NOAA's formula, good to about a minute. Near the poles, where the sun may not rise or set, days
    /// are kept between 4 and 20 hours long.
    public init(on date: Date, at place: Place, calendar: Calendar) {
        let noon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
        let day = Double(calendar.ordinality(of: .day, in: .year, for: noon) ?? 1)
        let y = 2 * Double.pi / 365.25 * (day - 1)
        let equation = 229.18 * (0.000075 + 0.001868 * cos(y) - 0.032077 * sin(y) - 0.014615 * cos(2 * y) - 0.040849 * sin(2 * y))
        let tilt = 0.006918 - 0.399912 * cos(y) + 0.070257 * sin(y) - 0.006758 * cos(2 * y) + 0.000907 * sin(2 * y)
            - 0.002697 * cos(3 * y) + 0.00148 * sin(3 * y)
        let latitude = place.latitude * .pi / 180
        let c = cos(90.833 * .pi / 180) / (cos(latitude) * cos(tilt)) - tan(latitude) * tan(tilt)
        let half = min(600, max(120, 4 * acos(min(1, max(-1, c))) * 180 / .pi))
        let middle = 720 - 4 * place.longitude - equation + Double(calendar.timeZone.secondsFromGMT(for: noon)) / 60
        func clock(_ m: Double) -> Int { ((Int(m.rounded()) % 1440) + 1440) % 1440 }
        self.init(rise: clock(middle - half), set: clock(middle + half))
    }
}
