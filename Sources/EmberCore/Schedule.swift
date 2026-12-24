import Foundation

public struct Look: Codable, Equatable, Sendable {
    /// Position on `Spectrum`.
    public var position: Double
    /// Remaps colors so nothing on screen is blue, at any warmth. Otherwise colors are only warmed.
    public var blocksBlue: Bool

    public init(position: Double, blocksBlue: Bool = false) {
        (self.position, self.blocksBlue) = (position, blocksBlue)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        position = try c.decode(Double.self, forKey: .position)
        // Up to version 2.3, blocking switched on by itself at candlelight.
        blocksBlue = try c.decodeIfPresent(Bool.self, forKey: .blocksBlue) ?? (position > Spectrum.candlelight)
    }

    public var changesColor: Bool { position > 0 || blocksBlue }

    public static let daylight = Look(position: 0)
    public static let ember = Look(position: 1, blocksBlue: true)
}

public enum Period: String, Codable, CaseIterable, Sendable {
    case day, evening, night
}

public struct SetPoint: Codable, Equatable, Sendable {
    /// Start, in minutes after midnight.
    public var minute: Int
    public var look: Look

    public init(minute: Int, look: Look) { (self.minute, self.look) = (minute, look) }
}

/// Day, evening and night follow each other around the clock, in that order.
public struct Schedule: Codable, Equatable, Sendable {
    public var enabled = false
    public var day = SetPoint(minute: 7 * 60, look: .daylight)
    public var evening = SetPoint(minute: 19 * 60, look: Look(position: Spectrum.position(kelvin: 3400)))
    public var night = SetPoint(minute: 22 * 60, look: .ember)

    public static let minutesPerDay = 1440
    /// Shortest a period can be made by dragging.
    public static let minimumLength = 30

    public init() {}

    public subscript(_ p: Period) -> SetPoint {
        get {
            switch p {
            case .day: day
            case .evening: evening
            case .night: night
            }
        }
        set {
            switch p {
            case .day: day = newValue
            case .evening: evening = newValue
            case .night: night = newValue
            }
        }
    }

    /// The period in effect at `date` and when it began.
    public func current(at date: Date, calendar: Calendar = .current) -> (period: Period, since: Date) {
        Period.allCases.map { p -> (period: Period, since: Date) in
            let m = self[p].minute
            let time = DateComponents(hour: m / 60, minute: m % 60, second: 0)
            // One second ahead so a period starting exactly now counts.
            let since = calendar.nextDate(after: date.addingTimeInterval(1), matching: time,
                                          matchingPolicy: .nextTime, direction: .backward)
            return (p, since ?? .distantPast)
        }
        .reduce((.day, .distantPast)) { $1.since >= $0.since ? $1 : $0 }
    }

    /// The period that begins next after `p`.
    public func following(_ p: Period) -> Period {
        Period.allCases.filter { $0 != p }.min { Self.gap(self[p].minute, self[$0].minute) < Self.gap(self[p].minute, self[$1].minute) }!
    }

    private static func gap(_ from: Int, _ to: Int) -> Int {
        ((to - from) % minutesPerDay + minutesPerDay) % minutesPerDay
    }

    /// Moves a start time as close to `minute` as its neighbors allow.
    public mutating func move(_ p: Period, to minute: Int) {
        let next = self[following(p)].minute
        let previousPeriod = Period.allCases.first { $0 != p && following($0) == p } ?? p
        let previous = self[previousPeriod].minute
        let room = Self.gap(previous, next)
        let low = Self.minimumLength, high = room - Self.minimumLength
        guard low <= high else { return }
        var offset = Self.gap(previous, minute)
        if offset < low || offset > high {
            // Outside the allowed arc: go to whichever end is nearer.
            let pastHigh = offset > high ? offset - high : Self.minutesPerDay
            let beforeLow = offset < low ? low - offset : Self.minutesPerDay - offset + low
            offset = pastHigh <= beforeLow ? high : low
        }
        self[p].minute = (previous + offset) % Self.minutesPerDay
    }
}
