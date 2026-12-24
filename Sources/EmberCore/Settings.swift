import Foundation

public enum InvertMode: String, Codable, CaseIterable, Sendable {
    case never, auto, always
}

/// Fixed colors to jump to. Only dragging them in the panel moves them.
public enum Point: String, CaseIterable, Sendable {
    case ember, red, yellow

    /// Deep colors come with blue blocked; yellow only warms, like Night Shift.
    public var blocksBlue: Bool { self != .yellow }
}

public struct Points: Codable, Equatable, Sendable {
    public var ember = 1.0, red = 0.75, yellow = Spectrum.position(kelvin: 2700)
    /// How close two points can get, so that both can still be grabbed.
    public static let gap = 0.075

    public init() {}

    public subscript(_ p: Point) -> Double {
        get {
            switch p {
            case .ember: ember
            case .red: red
            case .yellow: yellow
            }
        }
        set {
            switch p {
            case .ember: ember = newValue
            case .red: red = newValue
            case .yellow: yellow = newValue
            }
        }
    }

    /// Moves a point as close to `position` as the others allow. It can jump over them.
    public mutating func move(_ p: Point, to position: Double) {
        let goal = min(1, max(0, position)), others = Point.allCases.filter { $0 != p }.map { self[$0] }
        let spots = [goal] + others.flatMap { [$0 - Self.gap, $0 + Self.gap] }
        self[p] = spots.filter { s in (0...1).contains(s) && others.allSatisfy { abs($0 - s) > Self.gap - 1e-9 } }
            .min { abs($0 - goal) < abs($1 - goal) } ?? self[p]
    }
}

public struct Settings: Codable, Equatable, Sendable {
    public var isOn = true
    /// Used all day when there is no schedule.
    public var manual = Look.ember
    public var schedule = Schedule()
    /// A change made with a shortcut, kept until the next scheduled time.
    public var override: Look?
    /// How far apart colors spread between red and yellow with blue blocked: 0 is a single hue.
    public var hues = 0.6
    /// How much of the blue the filter takes out while it's on. 1 is all of it.
    public var filterStrength = 1.0
    public static let strengthRange = 0.1...1.0
    /// Flips light screens to dark while blue is blocked.
    public var invert = InvertMode.auto

    public var points = Points()
    /// What the main button returns to.
    public var last = Look.ember

    public init() {}

    // MARK: What the screen should show

    /// `preview` is a period being edited in the panel, shown even though it isn't its time.
    public func look(during period: Period, preview: Period? = nil) -> Look {
        if schedule.enabled, let preview, preview != period { return schedule[preview].look }
        return isOn ? chosen(during: period) : .daylight
    }

    /// The look for this period, whether or not Ember is on.
    private func chosen(during period: Period) -> Look {
        schedule.enabled ? (override ?? schedule[period].look) : manual
    }

    public func invertsLightScreens(systemIsDark: Bool) -> Bool {
        switch invert {
        case .never: false
        case .always: true
        case .auto: !systemIsDark
        }
    }

    public func appearance(of l: Look, systemIsDark: Bool) -> Appearance {
        let flip = l.blocksBlue && invertsLightScreens(systemIsDark: systemIsDark)
        return Appearance(position: l.position, flip: flip ? 1 : 0, hues: hues,
                          block: block(l))
    }

    /// How much blue is filtered in a look, from 0 to 1.
    public func block(_ l: Look) -> Double { l.blocksBlue ? filterStrength : 0 }

    // MARK: Changes from the panel, which are kept

    public mutating func edit(_ look: Look, for selected: Period, during period: Period) {
        remember(look)
        if schedule.enabled {
            schedule[selected].look = look
            guard selected == period else { return }
            override = nil
        } else {
            manual = look
        }
        isOn = true
    }

    /// Back to following the schedule. Also what happens when the next period starts.
    public mutating func resume() {
        override = nil
        isOn = true
    }

    // MARK: Changes from shortcuts, which last until the next scheduled time

    public mutating func adjust(during period: Period, _ change: (inout Look) -> Void) {
        guard isOn else { return }
        var l = look(during: period)
        change(&l)
        l.position = min(1, max(0, l.position))
        apply(l)
    }

    public func look(at point: Point) -> Look {
        Look(position: points[point], blocksBlue: point.blocksBlue)
    }

    /// Jumps to a point, or turns off if it's already there.
    public mutating func toggle(_ point: Point, during period: Period) {
        let l = look(at: point)
        if look(during: period) == l { isOn = false } else { apply(l) }
    }

    /// Blocks blue or stops, keeping the warmth. Turns Ember on if it was off.
    public mutating func toggleBlock(during period: Period) {
        var l = chosen(during: period)
        l.blocksBlue = !isOn || !l.blocksBlue
        apply(l)
    }

    public mutating func toggleOn(during period: Period) {
        if look(during: period).changesColor {
            isOn = false
        } else {
            isOn = true
            if !look(during: period).changesColor { apply(last) }
        }
    }

    private mutating func apply(_ l: Look) {
        remember(l)
        if schedule.enabled { override = l } else { manual = l }
        isOn = true
    }

    private mutating func remember(_ l: Look) {
        if l.position > 0.02 || l.blocksBlue { last = l }
    }

    /// Flips what is on screen now, going back to auto when that gives the right result.
    public mutating func toggleInvert(systemIsDark: Bool) {
        let want = !invertsLightScreens(systemIsDark: systemIsDark)
        invert = want == !systemIsDark ? .auto : (want ? .always : .never)
    }
}

// MARK: Loading

extension Settings {
    private enum Legacy: String, CodingKey {
        case lastEmber, lastWarm, lastWasEmber
        case enabled, mode, schedule, temperature, rangeLow, rangeHigh, neutral, invert
    }
    private struct LegacySchedule: Decodable {
        struct Point: Decodable { var minute: Int; var mode: String?; var temperature: Double }
        var enabled: Bool, day: Point, evening: Point, night: Point
    }

    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.manual) else {
            try loadLegacy(decoder)
            return
        }
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try c.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.isOn, &isOn)
        try read(.manual, &manual)
        try read(.schedule, &schedule)
        override = try c.decodeIfPresent(Look.self, forKey: .override)
        try read(.hues, &hues)
        try read(.filterStrength, &filterStrength)
        try read(.invert, &invert)
        if c.contains(.points) {
            try read(.points, &points)
            try read(.last, &last)
        } else {
            // Before version 2.4, the shortcuts returned to the last color used.
            let old = try decoder.container(keyedBy: Legacy.self)
            try adopt(ember: old.decodeIfPresent(Double.self, forKey: .lastEmber) ?? 1,
                      warm: old.decodeIfPresent(Double.self, forKey: .lastWarm) ?? points.yellow,
                      wasEmber: old.decodeIfPresent(Bool.self, forKey: .lastWasEmber) ?? true)
        }
    }

    /// One remembered red becomes the lighter of the two red points, unless it was nearly pure red.
    private mutating func adopt(ember: Double, warm: Double, wasEmber: Bool) {
        if ember > 1 - Points.gap { points.ember = ember } else { points.move(.red, to: ember) }
        points.move(.yellow, to: warm)
        last = wasEmber ? Look(position: ember, blocksBlue: true) : Look(position: warm)
    }

    /// Settings from versions 1.0 and 1.1, which had separate Warm and Red modes.
    private mutating func loadLegacy(_ decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Legacy.self)
        func number(_ key: Legacy, _ fallback: Double) throws -> Double {
            try c.decodeIfPresent(Double.self, forKey: key) ?? fallback
        }
        let low = try number(.rangeLow, 0), high = try number(.rangeHigh, 0.6)
        let hue = low + (high - low) * (try number(.neutral, 0))
        let emberSpot = Spectrum.position(blockedHue: hue)
        hues = hue < 1 ? min(1, max(0, (high - hue) / (1 - hue))) : 0
        let warmSpot = Spectrum.position(kelvin: try number(.temperature, 2700))
        let wasEmber = try c.decodeIfPresent(String.self, forKey: .mode) != "warm"
        adopt(ember: emberSpot, warm: warmSpot, wasEmber: wasEmber)
        let ember = Look(position: emberSpot, blocksBlue: true)
        let warm = Look(position: warmSpot)
        manual = wasEmber ? ember : warm
        isOn = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        invert = try c.decodeIfPresent(InvertMode.self, forKey: .invert) ?? .auto

        if let old = try c.decodeIfPresent(LegacySchedule.self, forKey: .schedule) {
            schedule.enabled = old.enabled
            func point(_ p: LegacySchedule.Point) -> SetPoint {
                let look: Look = switch p.mode {
                case "red": ember
                case "warm": Look(position: Spectrum.position(kelvin: p.temperature))
                default: .daylight
                }
                return SetPoint(minute: p.minute, look: look)
            }
            schedule.day = point(old.day)
            schedule.evening = point(old.evening)
            schedule.night = point(old.night)
        } else {
            schedule.night.look = ember
        }
    }
}
