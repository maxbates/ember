import Foundation

public enum InvertMode: String, Codable, CaseIterable, Sendable {
    case never, auto, always
}

/// Looks with a key of their own. Day is the one the schedule uses.
public enum SetPoint: String, Codable, CaseIterable, Sendable {
    case day, yellow, red
}

/// What the sliders in the panel change.
public enum Subject: Equatable, Sendable {
    case part(Period), yellow, red
}

/// Two kinds of changes: shortcuts change the screen until the next part of the day, and the panel's
/// sliders are saved. So no shortcut can overwrite a look.
public struct Settings: Codable, Equatable, Sendable {
    public var isOn = true
    public var schedule = Schedule()
    /// The part of the day that stays on when there is no schedule.
    public var fixed = Period.evening
    public var yellow = Look(0.28, shift: 0.3)
    public var red = Look(0.8, shift: 1, white: 0.85)
    /// Flips light screens to dark while blue light is shifted.
    public var invert = InvertMode.never

    // From shortcuts
    public private(set) var held: SetPoint?
    public private(set) var nudge = 0.0
    /// Blue light shift turned on or off, whatever the look says.
    public private(set) var shiftSwitch: Bool?

    public init() {}

    // MARK: What the screen should show

    public subscript(_ s: Subject) -> Look {
        get {
            switch s {
            case .part(let p): schedule[p].look
            case .yellow: yellow
            case .red: red
            }
        }
        set {
            switch s {
            case .part(let p): schedule[p].look = newValue
            case .yellow: yellow = newValue
            case .red: red = newValue
            }
        }
    }

    /// The look in use now, or the one being previewed.
    public func subject(at now: Moment, preview: Period? = nil) -> Subject {
        if let preview { return .part(preview) }
        return switch held {
        case .day: .part(.day)
        case .yellow: .yellow
        case .red: .red
        case nil: .part(schedule.enabled ? now.period : fixed)
        }
    }

    /// What's on screen. During a fade that's not yet the look of the current part of the day.
    public func look(at now: Moment, preview: Period? = nil) -> Look {
        if let preview { return schedule[preview].look }
        guard isOn else { return .daylight }
        return changed(held == nil && schedule.enabled ? now.look : self[subject(at: now)])
    }

    /// What the sliders show.
    public func edited(at now: Moment, preview: Period? = nil) -> Look {
        let l = self[subject(at: now, preview: preview)]
        return preview == nil ? changed(l) : l
    }

    private func changed(_ l: Look) -> Look {
        var l = l
        l.position = min(1, max(0, l.position + nudge))
        switch shiftSwitch {
        case true?: if l.shift == 0 { l.shift = 0.8 }
        case false?: l.shift = 0
        case nil: break
        }
        return l
    }

    /// Whether a shortcut changed something that the next part of the day will undo.
    public var isChanged: Bool { held != nil || nudge != 0 || shiftSwitch != nil }

    public func invertsLightScreens(systemIsDark: Bool) -> Bool {
        switch invert {
        case .never: false
        case .always: true
        case .auto: !systemIsDark
        }
    }

    public func appearance(of l: Look, systemIsDark: Bool) -> Appearance {
        let flip = l.shift > 0 && invertsLightScreens(systemIsDark: systemIsDark)
        return Appearance(position: l.position, shift: l.shift, white: l.white, flip: flip ? 1 : 0)
    }

    // MARK: Changes from the panel, which are kept

    public mutating func edit(at now: Moment, preview: Period?, _ change: (inout Look) -> Void) {
        let s = subject(at: now, preview: preview), was = edited(at: now, preview: preview)
        var l = was
        change(&l)
        // What a shortcut did to the other sliders stays temporary.
        if l.position != was.position { self[s].position = min(1, max(0, l.position)); nudge = 0 }
        if l.shift != was.shift { self[s].shift = min(1, max(0, l.shift)); shiftSwitch = nil }
        if l.white != was.white { self[s].white = min(Look.whiteRange.upperBound, max(Look.whiteRange.lowerBound, l.white)) }
        isOn = true
    }

    public mutating func toggleSchedule(at now: Moment) {
        schedule.enabled.toggle()
        fixed = now.period
        resume()
    }

    /// Back to following the schedule. Also what happens when the next part of the day starts.
    public mutating func resume() {
        (held, nudge, shiftSwitch) = (nil, 0, nil)
        isOn = true
    }

    // MARK: Changes from shortcuts, which last until the next part of the day

    /// Turning back on always returns to the schedule.
    public mutating func toggleOn(at now: Moment) {
        let turnOn = !isOn
        resume()
        isOn = turnOn
        if turnOn { fixed = now.period }
    }

    public mutating func use(_ p: SetPoint) {
        resume()
        held = p
    }

    /// Turns Ember on if it was off, starting from what the schedule says.
    public mutating func warm(by step: Double, at now: Moment) {
        if !isOn { resume() }
        let from = look(at: now).position, base = from - nudge
        nudge = min(1, max(0, from + step)) - base
        if abs(nudge) < 0.001 { nudge = 0 }
    }

    public mutating func toggleShift(at now: Moment) {
        if !isOn { resume() }
        let want = look(at: now).shift == 0
        shiftSwitch = nil
        if (look(at: now).shift > 0) != want { shiftSwitch = want }
    }

    /// Flips what is on screen now, going back to auto when that gives the right result.
    public mutating func toggleInvert(systemIsDark: Bool) {
        let want = !invertsLightScreens(systemIsDark: systemIsDark)
        invert = want == !systemIsDark ? .auto : (want ? .always : .never)
    }
}

// MARK: Loading

extension Settings {
    public init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        guard c.contains(.yellow) else {
            self = Settings(try OldSettings(from: decoder))
            return
        }
        func read<T: Decodable>(_ key: CodingKeys, _ value: inout T) throws {
            value = try c.decodeIfPresent(T.self, forKey: key) ?? value
        }
        try read(.isOn, &isOn)
        try read(.schedule, &schedule)
        try read(.fixed, &fixed)
        try read(.yellow, &yellow)
        try read(.red, &red)
        try read(.invert, &invert)
        try read(.held, &held)
        try read(.nudge, &nudge)
        try read(.shiftSwitch, &shiftSwitch)
    }

    /// Day, evening, night, yellow and red carry over. The ember point becomes the new late look.
    init(_ old: OldSettings) {
        self.init()
        func look(_ l: OldSettings.Look) -> Look { Look(l.position, shift: l.blocksBlue ? old.filterStrength : 0) }
        isOn = old.isOn
        invert = old.invert
        yellow = Look(old.points.yellow)
        red = Look(old.points.red, shift: old.filterStrength)
        schedule.enabled = old.schedule.enabled
        for (p, point) in [(Period.day, old.schedule.day), (.evening, old.schedule.evening), (.night, old.schedule.night)] {
            schedule[p].minute = point.minute
            schedule[p].followsSun = false
            schedule[p].look = look(point.look)
        }
        schedule.late.minute = (schedule.night.minute + 90) % 1440
        schedule.late.look = Look(old.points.ember, shift: old.filterStrength)
        if !schedule.enabled {
            // One look all day: use the closest of the ones that are left.
            let p = old.manual.position
            let near = [(old.points.yellow, 0), (old.points.red, 1), (old.points.ember, 2)].min { abs($0.0 - p) < abs($1.0 - p) }!.1
            if near == 2 { fixed = .late } else { held = near == 0 ? .yellow : .red }
        }
    }
}
