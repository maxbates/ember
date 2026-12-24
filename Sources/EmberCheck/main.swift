import EmberCore
import Foundation

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok    \(what)" : "FAIL  \(what)")
    if !ok { failures += 1 }
}
func close(_ a: Float, _ b: Float, _ e: Float = 0.002) -> Bool { abs(a - b) < e }

let steps = stride(from: Float(0), through: 1, by: 0.125)
let cube = steps.flatMap { r in steps.flatMap { g in steps.map { b in RGB(r, g, b) } } }
let white = RGB(1, 1, 1), black = RGB(0, 0, 0), blue = RGB(0, 0, 1), red = RGB(1, 0, 0)
func pipe(_ p: Double, flip: Double = 0, hues: Double = 0.6, block: Double = 1) -> Pipeline {
    Pipeline(Appearance(position: p, flip: flip, hues: hues, block: block))
}

func old23Strength() -> Double? { try? JSONDecoder().decode(Settings.self, from: Data(#"{"manual":{"position":0.3,"blocksBlue":true}}"#.utf8)).filterStrength }
// Color
var blueFree = true, inRange = true
for p in stride(from: 0.0, through: 1, by: 0.05) { for hues in [0.0, 0.4, 1] { for flip in [0.0, 0.5, 1] {
    let a = Appearance(position: p, flip: flip, hues: hues, block: 1), range = Pipeline.hueRange(a), f = Pipeline(a)
    for c in cube {
        let o = f.apply(c)
        if o.b != 0 { blueFree = false }
        if o.g < range.low * o.r - 0.002 || o.g > range.high * o.r + 0.002 { inRange = false }
    }
} } }
check(blueFree, "blocking removes all blue at any warmth")
check(inRange, "blocked colors stay inside the chosen range at any warmth")
// No warmth switches blocking on or off, or makes anything jump.
var biggest = Float(0)
for block in [0.0, 1] { for p in stride(from: 0.0, to: 1, by: 0.005) {
    let (x, y) = (pipe(p, block: block), pipe(p + 0.005, block: block))
    for c in cube { let (o, n) = (x.apply(c), y.apply(c)); biggest = max(biggest, abs(o.r - n.r), abs(o.g - n.g), abs(o.b - n.b)) }
} }
check(biggest < 0.03, "no color jumps anywhere along the bar (largest step \(biggest))")
check(pipe(0, block: 1).apply(white).b == 0 && close(pipe(0).apply(white).g, 0.72), "blocking works even at daylight")
check(pipe(0.9, block: 0).apply(blue).r == 0, "without blocking, warmth past 1900K only warms")
// Partial filtering
var partial = true, eases = true, fits = true
for p in stride(from: 0.0, through: 1, by: 0.1) { for h in [0.0, 0.46, 1] { var before: [Float]? = nil
    for k in stride(from: 0.1, through: 1, by: 0.05) {
        let f = pipe(p, hues: h, block: k), light = Spectrum.white(p).b, out = cube.map { f.apply($0).b }
        if out.contains(where: { $0 > light * Float(1 - k) + 0.003 }) { partial = false }
        if let before, zip(before, out).contains(where: { $1 > $0 + 0.003 }) { eases = false }; before = out
        // Exactly part unfiltered, part fully filtered
        let whole = pipe(p, hues: h), none = pipe(p, block: 0)
        for c in cube { let o = f.apply(c), a = none.apply(c), b = whole.apply(c), k = Float(k)
            // Colors get this much leeway next to pure red only.
            let slack: Float = p > 0.95 ? 0.05 : 0.003
            if !close(o.r, a.r + (b.r - a.r) * k) || !close(o.g, a.g + (b.g - a.g) * k, slack) || !close(o.b, a.b * (1 - k)) {
                if fits { print("      mix off at \(p) \(h) \(k): \(c) gives \(o)") }; fits = false } }
    } } }
check(partial, "at strength k, no color keeps more than 1 - k of its blue")
check(eases, "more strength never adds blue"); check(fits, "a partial filter is an exact mix of unfiltered and filtered")
var soft = Settings(); soft.filterStrength = 0.4
check(soft.appearance(of: .ember, systemIsDark: true).block == 0.4 && soft.appearance(of: Look(position: 0.3), systemIsDark: true).block == 0, "strength only counts while the filter is on")
check(old23Strength() == 1, "older settings filter fully")
// The pointer, which only the display tints
var pointerOK = true, whole = true
for p in stride(from: 0.0, through: 1, by: 0.05) { for h in [0.0, 0.46, 1] { for b in [0.0, 1] {
    let x = pipe(p, hues: h, block: b), w = Spectrum.white(p, block: b), d = x.display
    if d.r != 1 || d.b > w.b + 0.001 || d.g < w.g - 0.001 || d.g > max(w.g, 0.5) + 0.001 { pointerOK = false }
    // The filter must never need more than full brightness.
    for c in cube { let split = x.base.reduce(c) { $1.apply($0) }; let one = x.tint.dropLast().reduce(split) { $1.apply($0) }
        if let l = x.tint.last { let g = l.m[5] * one.r + l.m[6] * one.g + l.m[7] * one.b; if g > 1.001 { whole = false } } }
} } }
check(pointerOK, "the pointer is warmed close to the color of white"); check(whole, "sharing the warming never clips a color")
let atNight = pipe(0.775, hues: 0.46).display; print(String(format: "      pointer at night: green %.2f (white %.2f, before 1.00)", atNight.g, Spectrum.white(0.775, block: 1).g))
check(pipe(0.3, block: 0).tint.isEmpty && pipe(0.3, block: 0).base.isEmpty, "plain warming runs no filter")
// Fades between warming and blocking
var fadeOK = true, ends = true
for p in stride(from: 0.0, through: 1, by: 0.1) {
    for c in cube {
        let off = pipe(p, block: 0).apply(c), on = pipe(p).apply(c)
        let a = pipe(p, block: 0.0001).apply(c), b = pipe(p, block: 0.9999).apply(c)
        if !close(a.r, off.r, 0.01) || !close(a.g, off.g, 0.05) || !close(a.b, off.b, 0.01) || !close(b.r, on.r, 0.01) || !close(b.g, on.g, 0.01) || !close(b.b, on.b, 0.01) { ends = false }
    }
    for k in stride(from: 0.0, through: 1, by: 0.05) { let o = pipe(p, block: k).apply(white), w = Spectrum.white(p, block: k)
        if !close(o.r, w.r) || !close(o.g, w.g) || !close(o.b, w.b) { fadeOK = false } }
}
check(ends, "a blocking fade starts and ends without a jump"); check(fadeOK, "white takes a straight path through the fade")
var f = Appearance(position: 0.318), falls = true; let night = Appearance(position: 0.775, block: 1)
while f != night { let n = f.eased(toward: night, elapsed: 0.1, time: 20), x = Pipeline(f).apply(white), y = Pipeline(n).apply(white)
    if y.g > x.g + 0.001 || y.b > x.b + 0.001 { falls = false }; f = n }
check(falls, "evening to night only ever gets redder")
check(cube.allSatisfy { pipe(0, block: 0).apply($0) == $0 } && Appearance(position: 0).changesNothing, "daylight changes nothing")
check(pipe(1).apply(black) == black && close(pipe(1).apply(white).g, 0), "ember: white text becomes red on black")
check(close(pipe(1, flip: 1).apply(white).r, 0) && close(pipe(1, flip: 1).apply(black).r, 1), "ember flipped: light page becomes dark")
check(pipe(1).apply(blue).r >= 0.2 && pipe(1, flip: 1).apply(blue).r >= 0.5, "blue text stays visible in ember")
check(pipe(1).apply(blue).g > 0.1 && pipe(1).apply(red).g == 0, "blue and red get different hues in ember")
let ramp = stride(from: 0.0, through: 1, by: 0.01).map { Spectrum.white($0) }
check(zip(ramp, ramp.dropFirst()).allSatisfy { $1.g <= $0.g + 0.0001 && $1.b <= $0.b + 0.0001 }, "moving toward ember always gets redder")
check(abs(Spectrum.kelvin(Spectrum.position(kelvin: 2700)) - 2700) < 0.01, "color temperature round trip")
check(abs(Spectrum.blockedHue(Spectrum.position(blockedHue: 0.2)) - 0.2) < 0.001, "blocked hue round trip")

// White as f.lux sent it to this display, read from the gamma table: green and blue per red.
for (g, b) in [(0.961, 0.931), (0.955, 0.918), (0.954, 0.915), (0.865, 0.708)] {
    let same = stride(from: 6500.0, through: 1900, by: -5).map(Warmth.gains).min { abs(Double($0.b) - b) < abs(Double($1.b) - b) }!
    check(abs(Double(same.g) - g) < 0.006, String(format: "white matches f.lux at blue %.3f (green %.3f, f.lux %.3f)", b, same.g, g))
}
check(Warmth.gains(1900).b < 0.01, "blue runs out at candlelight on its own")
check(cube.allSatisfy { let o = pipe(0.75, hues: 1).apply($0); return o.g <= 0.721 * o.r + 0.002 }, "nothing blocked is greener than gold")

// Animation
var a = Appearance(position: 0), n = 0
let goal = Appearance(position: 1, flip: 1, hues: 0.3, block: 1)
while a != goal && n < 1000 { a = a.eased(toward: goal, elapsed: 1.0 / 60, time: 0.5); n += 1 }
check(a == goal && n < 90, "an animation arrives (\(n) frames)")
check(Appearance(position: 0).eased(toward: goal, elapsed: 0.01, time: 0) == goal, "zero time jumps")

// Schedule
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "America/New_York")!
func at(_ d: Int, _ h: Int, _ m: Int, _ month: Int = 12) -> Date { cal.date(from: DateComponents(year: 2026, month: month, day: d, hour: h, minute: m))! }
let plan = Schedule()
func now(_ d: Date, _ s: Schedule = plan) -> Period { s.current(at: d, calendar: cal).period }
check(now(at(23, 12, 0)) == .day && now(at(23, 20, 0)) == .evening && now(at(23, 23, 0)) == .night, "right period through the day")
check(now(at(24, 3, 0)) == .night && plan.current(at: at(24, 3, 0), calendar: cal).since == at(23, 22, 0), "night carries past midnight")
check(now(at(23, 19, 0)) == .evening && now(at(23, 18, 59)) == .day, "switches on the minute")
check(now(at(8, 6, 59, 3)) == .night && now(at(8, 7, 0, 3)) == .day, "daylight saving day works")
check(plan.following(.day) == .evening && plan.following(.night) == .day, "periods follow each other")
var m = plan; m.move(.evening, to: 23 * 60)
check(m.evening.minute == 21 * 60 + 30, "evening can't be dragged past night")
m = plan; m.move(.night, to: 60); check(m.night.minute == 60 && m.following(.night) == .day, "night can start after midnight")
m.move(.night, to: 12 * 60); check(m.night.minute == 6 * 60 + 30 || m.night.minute == 19 * 60 + 30, "night stops at a neighbor")
var orderHolds = true
for p in Period.allCases { for t in stride(from: 0, to: 1440, by: 5) { m = plan; m.move(p, to: t)
    if m.following(.day) != .evening || m.following(.evening) != .night { orderHolds = false } } }
check(orderHolds, "dragging never reorders periods")

// Behavior
var s = Settings()
s.schedule.enabled = true
check(s.look(during: .night).position == 1 && s.look(during: .day) == .daylight, "schedule decides the look")
check(s.look(during: .day, preview: .night).position == 1, "editing another period previews it")
s.adjust(during: .evening) { $0.position += 0.1 }
check(s.override != nil && s.schedule == { var x = Schedule(); x.enabled = true; return x }(), "shortcuts don't change the schedule")
s.resume(); check(s.look(during: .evening) == s.schedule.evening.look, "the next period clears a shortcut's change")
s.toggleOn(during: .evening); check(s.look(during: .evening) == .daylight, "main button turns off")
s.toggleOn(during: .evening); check(s.look(during: .evening) == s.schedule.evening.look, "main button turns back on")
s.toggle(.ember, during: .evening); check(s.look(during: .evening) == .ember, "ember shortcut")
s.toggle(.ember, during: .evening); check(s.look(during: .evening) == .daylight, "ember shortcut again turns off")
s.edit(Look(position: 0.4), for: .evening, during: .evening)
check(s.schedule.evening.look.position == 0.4 && s.isOn && s.override == nil, "panel edits are kept")
s.schedule.enabled = false; s.manual = .daylight; s.toggleOn(during: .day)
check(s.manual.position > 0, "main button does something from daylight")
for _ in 0..<50 { s.adjust(during: .day) { $0.position += 0.05 } }
check(s.manual == Look(position: 1, blocksBlue: s.manual.blocksBlue), "shortcuts stop at the limits")
s.toggleInvert(systemIsDark: true); check(s.invert == .always, "flip in dark mode")
s.toggleInvert(systemIsDark: true); check(s.invert == .auto, "flip back returns to auto")

// Points
var q = Settings(); let set = q.points
q.toggle(.red, during: .day); check(q.manual == Look(position: 0.75, blocksBlue: true), "R goes to its point")
q.adjust(during: .day) { $0.position += 0.04 }; q.adjust(during: .day) { $0.position += 0.04 }
check(q.points == set && abs(q.manual.position - 0.83) < 1e-9, "[ and ] move the color, not the point")
q.toggle(.red, during: .day); check(q.isOn && q.manual.position == 0.75, "R again returns to its point")
q.toggle(.red, during: .day); check(!q.isOn, "R at its point turns off")
q.toggle(.yellow, during: .day); check(q.isOn && !q.manual.blocksBlue && q.manual.position == set.yellow, "Y only warms")
q.toggleBlock(during: .day); check(q.manual.blocksBlue && q.manual.position == set.yellow, "T blocks blue and keeps the warmth")
q.adjust(during: .day) { $0.position -= 0.2 }; check(q.manual.blocksBlue, "blocking stays on while the color moves")
q.toggleBlock(during: .day); check(!q.manual.blocksBlue && q.points == set, "T again stops blocking")
q.edit(Look(position: 0.6), for: .day, during: .day); check(q.points == set && !q.manual.blocksBlue, "the color bar changes neither points nor blocking")
q.isOn = false; q.toggleBlock(during: .day); check(q.isOn && q.manual.blocksBlue, "T turns Ember on when it was off")
var apart = true
for p in Point.allCases { for t in stride(from: 0.0, through: 1, by: 0.01) { var x = Points(); x.move(p, to: t)
    for a in Point.allCases { for b in Point.allCases where a != b { if abs(x[a] - x[b]) < Points.gap - 1e-6 { apart = false } } }
    if abs(x[p] - t) > Points.gap * 2 { apart = false } } }
check(apart, "points can go anywhere but never overlap")

// Saving
check(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)) == s, "settings survive saving")
let v10 = #"{"neutral":0.0165,"rangeLow":0,"enabled":false,"invert":"auto","rangeHigh":0.796,"strength":1,"brightness":0.9}"#
var old = try JSONDecoder().decode(Settings.self, from: Data(v10.utf8))
check(!old.isOn && old.manual.position > 0.97 && abs(old.hues - 0.793) < 0.01, "version 1.0 settings carry over")
let v11 = #"{"enabled":true,"mode":"warm","temperature":3000,"warmBrightness":0.8,"rangeLow":0,"rangeHigh":0.6,"neutral":0,"brightness":0.7,"strength":1,"invert":"never","schedule":{"enabled":true,"day":{"minute":400,"temperature":5500},"evening":{"minute":1100,"mode":"warm","temperature":3400},"night":{"minute":1300,"mode":"red","temperature":1900}}}"#
old = try JSONDecoder().decode(Settings.self, from: Data(v11.utf8))
check(abs(Spectrum.kelvin(old.manual.position) - 3000) < 1 && old.schedule.enabled && old.schedule.day.look == .daylight
    && abs(Spectrum.kelvin(old.schedule.evening.look.position) - 3400) < 1 && old.schedule.night.look == .ember
    && old.invert == .never, "version 1.1 settings carry over")

let v23 = #"{"schedule":{"day":{"look":{"brightness":1,"position":0.047},"minute":420},"enabled":true,"night":{"look":{"brightness":1,"position":0.77},"minute":1275},"evening":{"look":{"brightness":1,"position":0.318},"minute":1050}},"lastEmber":0.77,"isOn":true,"lastWasEmber":false,"invert":"auto","hues":0.46,"lastWarm":0.318,"manual":{"brightness":1,"position":0.889}}"#
old = try JSONDecoder().decode(Settings.self, from: Data(v23.utf8))
check(old.points.ember == 1 && old.points.red == 0.77 && old.points.yellow == 0.318 && old.schedule.night.look == Look(position: 0.77, blocksBlue: true)
    && old.schedule.evening.look == Look(position: 0.318) && old.hues == 0.46, "version 2.3 settings carry over")
let dimmed = try JSONDecoder().decode(Look.self, from: Data(#"{"position":0.3,"brightness":0.4,"blocksBlue":false}"#.utf8))
check(Pipeline(old.appearance(of: dimmed, systemIsDark: true)).apply(white).r == 1, "dimming from an older version is gone")

print(failures == 0 ? "All checks passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
