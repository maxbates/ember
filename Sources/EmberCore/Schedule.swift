import Foundation

public enum Period: String, Codable, CaseIterable, Sendable {
    case day, evening, night, late

    /// What it can follow instead of the clock.
    public var sunEvent: String { self == .day ? "sunrise" : "sunset" }
}

/// When a part of the day starts, and what the screen looks like during it.
public struct Part: Codable, Equatable, Sendable {
    /// Starts by the sun instead of the clock.
    public var followsSun = false
    /// Start, in minutes after midnight. Kept while following the sun.
    public var minute: Int
    /// Minutes after the sun event, or before it if negative.
    public var offset = 0
    /// Minutes it takes to get to the new look.
    public var fade: Int
    public var look: Look

    public init(minute: Int, followsSun: Bool = false, fade: Int, look: Look) {
        (self.minute, self.followsSun, self.fade, self.look) = (minute, followsSun, fade, look)
    }
}

/// Evening, night, late and day follow each other in that order, between 2 PM and 10 AM. Times here
/// are minutes after 2 PM unless they're called `minute`, so that they never wrap at midnight.
public struct Schedule: Codable, Equatable, Sendable {
    public var enabled = true
    /// The evening matches Night Shift at its warmest, and the night is the same color with softer white.
    public var evening = Part(minute: 19 * 60, followsSun: true, fade: 60, look: Look(Spectrum.position(kelvin: 2700)))
    public var night = Part(minute: 22 * 60, fade: 20, look: Look(Spectrum.position(kelvin: 2700), white: 0.9))
    public var late = Part(minute: 23 * 60 + 30, fade: 20, look: Look(0.57, shift: 0.3, white: 0.9))
    public var day = Part(minute: 7 * 60, followsSun: true, fade: 30, look: .daylight)

    public static let order: [Period] = [.evening, .night, .late, .day]
    /// From 2 PM to 10 AM.
    public static let length = 1200
    private static let origin = 14 * 60
    /// Closest two starts can get.
    public static let gap = 15
    public static let longestFade = 120

    public init() {}

    public subscript(_ p: Period) -> Part {
        get {
            switch p {
            case .day: day
            case .evening: evening
            case .night: night
            case .late: late
            }
        }
        set {
            switch p {
            case .day: day = newValue
            case .evening: evening = newValue
            case .night: night = newValue
            case .late: late = newValue
            }
        }
    }

    public static func minute(at t: Int) -> Int { (t + origin + 1440) % 1440 }
    /// From the clock to minutes after 2 PM. Late morning goes to whichever end is meant.
    private static func time(_ minute: Int, for p: Period) -> Int {
        let t = ((minute - origin) % 1440 + 1440) % 1440
        return t < length ? t : p == .day ? length : 0
    }

    private func wanted(_ p: Period, _ sun: Sun) -> Int {
        let part = self[p]
        return Self.time(part.followsSun ? (p == .day ? sun.rise : sun.set) + part.offset : part.minute, for: p)
    }

    /// Start times in `order`. Kept apart, as the sun can move one past another.
    public func starts(_ sun: Sun) -> [Int] {
        var out: [Int] = []
        for (i, p) in Self.order.enumerated() {
            let low = (out.last ?? 0) + Self.gap, high = Self.length - 30 - (3 - i) * Self.gap
            out.append(min(high, max(low, wanted(p, sun))))
        }
        return out
    }

    public func start(of p: Period, _ sun: Sun) -> Int { starts(sun)[Self.order.firstIndex(of: p)!] }

    /// How long the change to `p` really takes. It has to be over by the time the next one starts.
    public func fade(of p: Period, _ sun: Sun) -> Int {
        let i = Self.order.firstIndex(of: p)!, s = starts(sun) + [Self.length]
        return min(self[p].fade, s[i + 1] - s[i])
    }

    /// The part of the day at a time, and the look, which may be on its way from the one before.
    public func at(_ t: Double, _ sun: Sun) -> (period: Period, look: Look, isFading: Bool) {
        let s = starts(sun)
        guard let i = s.lastIndex(where: { Double($0) <= t }), t < Double(Self.length) else { return (.day, day.look, false) }
        let p = Self.order[i], fade = Double(fade(of: p, sun)), since = t - Double(s[i])
        guard since < fade else { return (p, self[p].look, false) }
        return (p, self[Self.order[(i + 3) % 4]].look.mixed(with: self[p].look, since / fade), true)
    }

    public func following(_ p: Period) -> Period {
        Self.order[(Self.order.firstIndex(of: p)! + 1) % 4]
    }

    // MARK: Changes

    /// Moves a start as close to `t` as its neighbors allow, in steps of 5 minutes. One that follows
    /// the sun keeps doing so, from further away.
    public mutating func move(_ p: Period, to t: Int, _ sun: Sun) {
        let i = Self.order.firstIndex(of: p)!, s = starts(sun)
        let low = i > 0 ? s[i - 1] + Self.gap : Self.gap, high = i < 3 ? s[i + 1] - Self.gap : Self.length - 30
        let t = min(high, max(low, t))
        func steps(_ m: Int) -> Int { Int((Double(m) / 5).rounded()) * 5 }
        self[p].minute = Self.minute(at: steps(t))
        if self[p].followsSun { self[p].offset = steps(t - Self.time(p == .day ? sun.rise : sun.set, for: p)) }
    }

    public mutating func setFade(_ p: Period, _ minutes: Int, _ sun: Sun) {
        let i = Self.order.firstIndex(of: p)!, s = starts(sun) + [Self.length]
        let steps = Int((Double(minutes) / 5).rounded()) * 5
        self[p].fade = max(0, min(steps, Self.longestFade, (s[i + 1] - s[i]) / 5 * 5))
    }

    /// Switching between the sun and the clock. Going to the clock keeps the time it had.
    public mutating func follow(_ p: Period, sun follows: Bool, _ sun: Sun) {
        guard self[p].followsSun != follows else { return }
        if !follows { self[p].minute = Self.minute(at: start(of: p, sun)) }
        self[p].followsSun = follows
        self[p].offset = 0
    }
}

/// Where in the schedule we are.
public struct Moment: Equatable, Sendable {
    /// Minutes after 2 PM. Past `Schedule.length` in late morning.
    public var time: Double
    public var sun: Sun
    public var period: Period
    /// The scheduled look, which may be halfway through a fade.
    public var look: Look
    public var isFading: Bool
    /// Tells this stretch of the schedule from the same one on other days.
    public var id: String

    public init(_ schedule: Schedule, at date: Date, place: Place, calendar: Calendar = .current) {
        // A schedule day runs from 2 PM to 2 PM and uses one sunset and the next sunrise, so nothing
        // shifts at midnight.
        let c = calendar.dateComponents([.hour, .minute, .second], from: date)
        let clock = Double(c.hour! * 60 + c.minute!) + Double(c.second!) / 60
        let first = calendar.date(byAdding: .day, value: clock < 840 ? -1 : 0, to: date)!
        let next = calendar.date(byAdding: .day, value: 1, to: first)!
        sun = Sun(rise: Sun(on: next, at: place, calendar: calendar).rise, set: Sun(on: first, at: place, calendar: calendar).set)
        time = clock < 840 ? clock + 600 : clock - 840
        let now = schedule.at(time, sun)
        (period, look, isFading) = (now.period, now.look, now.isFading)
        // Daytime carries on past 2 PM.
        let began = period == .day && time < 600 ? calendar.date(byAdding: .day, value: -1, to: first)! : first
        let d = calendar.dateComponents([.year, .month, .day], from: began)
        id = "\(d.year!)-\(d.month!)-\(d.day!) \(period.rawValue)"
    }

    public init(time: Double, sun: Sun, _ schedule: Schedule) {
        let now = schedule.at(time, sun)
        (self.time, self.sun, period, look, isFading, id) = (time, sun, now.period, now.look, now.isFading, "")
    }

    /// Minutes until the next start.
    public func untilNext(_ schedule: Schedule) -> Double {
        let next = Double(schedule.start(of: schedule.following(period), sun))
        return next > time ? next - time : next + 1440 - time
    }
}
