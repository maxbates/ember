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
func pipe(_ p: Double, _ shift: Double = 0, white: Double = 1, flip: Double = 0, tables: Bool = true) -> Pipeline {
    Pipeline(Appearance(position: p, shift: shift, white: white, flip: flip), tables: tables)
}
/// What ends up on screen, for many colors.
func seen(_ p: Pipeline) -> (RGB) -> RGB {
    let f = p.filter(), d = p.display
    return { let o = f($0); return RGB(o.r * d.r, o.g * d.g, o.b * d.b) }
}
let warmths = Array(stride(from: 0.0, through: 1, by: 0.1)), shifts = [0, 0.1, 0.25, 0.5, 0.75, 1.0], levels = [0.6, 0.8, 1]

// MARK: Color

check(cube.allSatisfy { pipe(0).apply($0) == $0 } && pipe(0).isEmpty && Appearance().changesNothing, "daylight changes nothing")
var blueFree = true, less = true, reach = true, grays = true, ordered = true, white0 = true
for tables in [true, false] { for p in warmths { for k in shifts { for l in levels { for fl in [0.0, 1] {
    let f = pipe(p, k, white: l, flip: fl, tables: tables), see = seen(f), d = f.display, light = Spectrum.white(p)
    for c in cube {
        let raw = f.filter(c), o = see(c)
        if k == 1 && o.b != 0 { blueFree = false }
        if o.b > light.b * Float(1 - k) * 1.12 + 0.004 { less = false }
        if max(raw.r, raw.g, raw.b) > 1 || min(raw.r, raw.g, raw.b) < 0 { reach = false }
    }
    guard tables, fl == 0 else { continue }
    let w = see(white)
    if !close(w.r, d.r) || !close(w.g, d.g) || !close(w.b, d.b) || !close(w.r, Float(l)) { white0 = false }
    var last = RGB(-1, -1, -1)
    for v in stride(from: Float(0), through: 1, by: 0.02) { let o = see(RGB(v, v, v))
        if !close(o.g * d.r, o.r * d.g, 0.003) || !close(o.b * d.r, o.r * d.b, 0.003) { grays = false }
        if o.r < last.r { ordered = false }; last = o }
} } } } }
check(blueFree, "at full shift nothing on screen is blue, at any warmth")
check(less, "no color keeps more blue than the shift allows")
check(reach, "the filter never needs more than the display has")
check(white0, "white gets its whole color and brightness from the display, so the pointer and lock screen match")
check(grays, "grays take the color of the light"); check(ordered, "a lighter gray never ends up darker")

// No setting makes a color jump. In light, since pixel values shoot up from zero.
func lit(_ v: RGB) -> RGB { RGB(pow(v.r, 2.2), pow(v.g, 2.2), pow(v.b, 2.2)) }
var biggest = Float(0)
func compare(_ a: Pipeline, _ b: Pipeline) { let (x, y) = (seen(a), seen(b))
    for c in cube { let (o, n) = (lit(x(c)), lit(y(c))); biggest = max(biggest, abs(o.r - n.r), abs(o.g - n.g), abs(o.b - n.b)) } }
for k in shifts { for p in stride(from: 0.0, to: 1, by: 0.01) { compare(pipe(p, k), pipe(p + 0.01, k)) } }
for p in warmths { for k in stride(from: 0.0, to: 1, by: 0.01) { compare(pipe(p, k), pipe(p, k + 0.01)); compare(pipe(p, 0.5, white: 0.6 + k * 0.4), pipe(p, 0.5, white: 0.604 + k * 0.4)) } }
check(biggest < 0.08, "no slider makes a color jump (largest of 100 steps \(biggest))")
var even = true
for p in stride(from: 0.0, through: 1, by: 0.05) { for c in [white, blue, RGB(0.7, 0.8, 1)] { let whole = seen(pipe(p))(c).b
    for k in stride(from: 0.0, through: 1, by: 0.05) where !close(seen(pipe(p, k))(c).b, whole * Float(1 - k), 0.004) { even = false } } }
check(even, "blue light shift takes blue away evenly over the whole slider, at any warmth")

// Warming like Night Shift
/// What Night Shift does to light on this display at each temperature, as macOS reported it, and
/// what True Tone did on its own at the time.
let nightShift: [(Double, [Float])] = [
    (2700, [0.6463, 0.3158, 0.0380, -0.0152, 0.3729, 0.0030, -0.0179, -0.0554, 0.1329]),
    (3000, [0.6739, 0.2894, 0.0367, -0.0139, 0.4243, 0.0032, -0.0177, -0.0567, 0.1705]),
    (3458, [0.7145, 0.2511, 0.0344, -0.0120, 0.4993, 0.0034, -0.0172, -0.0572, 0.2326]),
    (4100, [0.7657, 0.2038, 0.0305, -0.0097, 0.5923, 0.0034, -0.0157, -0.0543, 0.3306]),
    (5000, [0.8246, 0.1514, 0.0240, -0.0072, 0.6965, 0.0029, -0.0126, -0.0445, 0.4782]),
]
let trueTone: [Float] = [0.8983, 0.0885, 0.0132, -0.0042, 0.8229, 0.0015, -0.0068, -0.0235, 0.7096]
func applied(_ m: [Float], _ c: RGB) -> RGB {
    let l = [c.r, c.g, c.b].map { pow($0, 2.2) }
    func row(_ i: Int) -> Float { pow(max(0, m[i] * l[0] + m[i + 1] * l[1] + m[i + 2] * l[2]), 1 / 2.2) }
    return RGB(row(0), row(3), row(6))
}
for (kelvin, m) in nightShift {
    let p = Spectrum.position(kelvin: kelvin)
    func off(_ tables: Bool) -> Float { let f = seen(pipe(p, tables: tables)); return cube.map { c in
        let want = applied(m, c), o = applied(trueTone, f(c)); return abs(o.r - want.r) + abs(o.g - want.g) + abs(o.b - want.b) }.reduce(0, +) / Float(cube.count * 3) }
    let now = off(true), scaled = off(false)
    check(now < 0.035 && now < scaled * 0.6, String(format: "warming matches Night Shift at %.0fK (average off by %.3f, scaling alone %.3f)", kelvin, now, scaled))
}

// Telling colors apart, in CIE Lab, where 10 is a clear difference
func lab(_ c: RGB) -> [Float] {
    let l = lit(c), xyz = [0.4125 * l.r + 0.3576 * l.g + 0.1804 * l.b, 0.2127 * l.r + 0.7152 * l.g + 0.0722 * l.b, 0.0193 * l.r + 0.1192 * l.g + 0.9503 * l.b]
    let f = zip(xyz, [0.9505, 1, 1.089] as [Float]).map { cbrt($0 / $1) }
    return [116 * f[1] - 16, 500 * (f[0] - f[1]), 200 * (f[1] - f[2])]
}
func gap(_ a: RGB, _ b: RGB) -> Float { sqrt(zip(lab(a), lab(b)).map { ($0 - $1) * ($0 - $1) }.reduce(0, +)) }
let named: [(String, RGB)] = [("red", RGB(1, 0.27, 0.27)), ("yellow", RGB(0.96, 0.84, 0.24)), ("green", RGB(0.25, 0.78, 0.38)), ("blue", RGB(0.24, 0.47, 1)), ("purple", RGB(0.66, 0.36, 0.96))]
for k in [0.25, 0.5, 0.75, 1] {
    let f = seen(pipe(0.35, k)); var closest = (Float.infinity, "")
    for i in named.indices { for j in 0..<i { let g = gap(f(named[i].1), f(named[j].1)); if g < closest.0 { closest = (g, "\(named[j].0) and \(named[i].0)") } } }
    check(closest.0 > 15, "at \(Int(k * 100))% shift all colors stay apart (closest: \(closest.1), \(Int(closest.0)))")
}
let full = seen(pipe(0.35, 1))
check(gap(full(named[2].1), full(named[3].1)) > 25, "green and blue stay apart without blue light")
check(full(RGB(0, 1, 0)).g > full(RGB(0, 1, 0)).r, "green stays green")

// Pure red
let ember = seen(pipe(1, 1))
check(cube.allSatisfy { ember($0).g == 0 && ember($0).b == 0 } && ember(black) == black, "the red end is pure red on black")
let text = [RGB(0, 0.48, 1), RGB(0.2, 0.78, 0.35), RGB(0.2, 0.68, 0.9), RGB(0.3, 0.64, 1)]
check(text.allSatisfy { ember($0).r > 0.35 }, "blue, green and cyan text stay readable there (\(text.map { ember($0).r }))")
let flipped = pipe(1, 1, flip: 1)
check(close(flipped.apply(white).r, 0) && close(flipped.apply(black).r, 1), "flipped: a light page becomes dark")

// White level
let soft = seen(pipe(0, 0, white: 0.6))
check(close(soft(white).r, 0.6) && soft(RGB(0.3, 0.3, 0.3)).r > 0.26, "white level lowers white and mostly leaves dark tones (0.3 becomes \(soft(RGB(0.3, 0.3, 0.3)).r))")

// What the window server makes of the table: straight lines between entries.
var rough = Float(0), roughGray = Float(0); let size = Pipeline.tableSize
for (p, k, l, fl) in [(0.1, 0.0, 1.0, 0.0), (0.35, 0, 1, 0), (1, 0, 1, 0), (0.35, 0.3, 1, 0), (0.55, 0.8, 0.9, 0), (0.75, 0.4, 0.6, 1), (0.35, 1, 1, 0), (1, 1, 0.75, 0), (0, 1, 1, 0)] {
    let q = pipe(p, k, white: l, flip: fl), f = q.filter(), d = q.display, t = q.table()!
    func look(_ c: RGB) -> RGB { var o = RGB(0, 0, 0); let q = [c.r, c.g, c.b].map { $0 * Float(size - 1) }, lo = q.map { min(size - 2, Int($0)) }
        for i in 0..<8 { var w = Float(1), at = 0; for (a, stride) in [1, size, size * size].enumerated() { let up = i >> a & 1, x = q[a] - Float(lo[a]); w *= up > 0 ? x : 1 - x; at += (lo[a] + up) * stride }; let e = t[at]; o = RGB(o.r + w * e.r, o.g + w * e.g, o.b + w * e.b) }; return o }
    for i in 0..<4000 { let c = RGB(Float(i * 37 % 256) / 255, Float(i * 101 % 256) / 255, Float(i * 173 % 256) / 255), a = look(c), b = f(c)
        rough = max(rough, abs(a.r - b.r) * d.r, abs(a.g - b.g) * d.g, abs(a.b - b.b) * d.b) }
    for i in 0...255 { let v = Float(i) / 255, c = RGB(v, v, v), a = look(c), b = f(c); roughGray = max(roughGray, abs(a.r - b.r), abs(a.g - b.g), abs(a.b - b.b)) }
}
check(rough < 0.05 && roughGray < 0.008, "the table is fine enough (off by at most \(rough), grays \(roughGray))")
let ramp = stride(from: 0.0, through: 1, by: 0.01).map { Spectrum.white($0) }
check(zip(ramp, ramp.dropFirst()).allSatisfy { $1.g <= $0.g + 0.0001 && $1.b <= $0.b + 0.0001 }, "more warmth always gets redder")
check(abs(Spectrum.kelvin(Spectrum.position(kelvin: 2700)) - 2700) < 0.01, "color temperature round trip")
// White as f.lux sent it to this display, read from the gamma table: green and blue per red.
for (g, b) in [(0.961, 0.931), (0.955, 0.918), (0.954, 0.915), (0.865, 0.708)] {
    let same = stride(from: 6500.0, through: 1900, by: -5).map(Warmth.gains).min { abs(Double($0.b) - b) < abs(Double($1.b) - b) }!
    check(abs(Double(same.g) - g) < 0.006, String(format: "white matches f.lux at blue %.3f (green %.3f, f.lux %.3f)", b, same.g, g))
}

// Animation
var a = Appearance(), n = 0
let goal = Appearance(position: 1, shift: 1, white: 0.7, flip: 1)
while a != goal && n < 1000 { a = a.eased(toward: goal, elapsed: 1.0 / 60, time: 0.5); n += 1 }
check(a == goal && n < 90, "an animation arrives (\(n) frames)")
check(Appearance().eased(toward: goal, elapsed: 0.01, time: 0) == goal, "zero time jumps")

// MARK: Sun

func calendar(_ zone: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c }
func date(_ c: Calendar, _ month: Int, _ day: Int, _ h: Int = 12, _ m: Int = 0, _ s: Int = 0) -> Date { c.date(from: DateComponents(year: 2026, month: month, day: day, hour: h, minute: m, second: s))! }
// Published times: timeanddate.com and the US Naval Observatory.
for (zone, lat, long, month, day, rise, set) in [("America/New_York", 40.71, -74.01, 6, 21, 5 * 60 + 25, 20 * 60 + 31), ("America/New_York", 40.71, -74.01, 12, 21, 7 * 60 + 17, 16 * 60 + 32),
                                                 ("Europe/London", 51.51, -0.13, 6, 21, 4 * 60 + 43, 21 * 60 + 21), ("Australia/Sydney", -33.87, 151.21, 12, 21, 5 * 60 + 41, 20 * 60 + 5)] {
    let c = calendar(zone), sun = Sun(on: date(c, month, day), at: Place(latitude: lat, longitude: long), calendar: c)
    check(abs(sun.rise - rise) <= 3 && abs(sun.set - set) <= 3, "sun in \(zone), month \(month): \(sun.rise / 60):\(sun.rise % 60), \(sun.set / 60):\(sun.set % 60)")
}
let ny = calendar("America/New_York"), home = Place.estimated(for: ny.timeZone)
check(abs(home.latitude - 40.71) < 0.05 && abs(home.longitude + 74.01) < 0.05, "a time zone gives its main city (\(home))")
let unknown = Place.estimated(for: TimeZone(identifier: "America/New_York")!, table: nil)
check(unknown.latitude == 40 && abs(unknown.longitude + 75) < 0.01, "without the list, the offset gives a longitude")
var zonesOK = true, count = 0
for id in TimeZone.knownTimeZoneIdentifiers { let c = calendar(id), place = Place.estimated(for: c.timeZone); count += 1
    for month in 1...12 { let sun = Sun(on: date(c, month, 15), at: place, calendar: c), s = Schedule().starts(sun)
        if zip(s, s.dropFirst()).contains(where: { $1 - $0 < Schedule.gap }) || s[0] < Schedule.gap || s[3] >= Schedule.length { zonesOK = false } } }
check(zonesOK, "the schedule stays in order in all \(count) time zones, all year")

// MARK: Schedule

let sun = Sun(rise: 7 * 60 + 17, set: 16 * 60 + 32)
var plan = Schedule()
func at(_ h: Int, _ m: Int = 0, _ s: Schedule = plan, day: Int = 21, month: Int = 12, sec: Int = 0) -> Moment { Moment(s, at: date(ny, month, day, h, m, sec), place: Place(latitude: 40.71, longitude: -74.01), calendar: ny) }
check([at(12), at(15), at(18), at(22, 30), at(23, 45), at(3), at(6, 59), at(11)].map(\.period) == [.day, .day, .evening, .night, .late, .late, .late, .day], "right part through the day")
check(at(22).period == .night && at(21, 59, sec: 59).period == .evening, "changes on the second")
check(at(21, 59).look == plan.evening.look && at(22, 0).look == plan.evening.look && at(22, 20).look == plan.night.look, "a fade starts at the start time and takes as long as asked")
let half = at(22, 10); check(half.isFading && abs(half.look.white - 0.95) < 1e-9 && !at(22, 20).isFading, "halfway through a fade the look is halfway")
var smooth = true; for (p, other) in [(at(23, 59, sec: 59), at(0, day: 22)), (at(13, 59, sec: 59), at(14))] { if p.look != other.look || p.id != other.id { smooth = false } }
check(smooth, "nothing changes at midnight or 2 PM")
check(at(20).id == "2026-12-21 evening" && at(3, day: 22).id == "2026-12-21 late" && at(9, day: 22).id == at(15, day: 22).id && at(9, day: 22).id != at(9, day: 21).id, "each stretch has its own name")
check(at(4, day: 8, month: 3).period == .late && at(9, day: 8, month: 3).period == .day, "daylight saving day works")
var instant = plan; instant.setFade(.night, 0, sun); check(at(22, 0, instant).look == plan.night.look, "a fade of zero is instant")
check(abs(at(20).untilNext(plan) - 120) < 0.01 && abs(at(11).untilNext(plan) - (16 * 60 + 32 - 11 * 60)) < 2, "time until the next part")

var m = plan; m.move(.evening, to: 3 * 60 + 30, sun)
check(m.evening.followsSun && m.evening.offset == 60 && m.start(of: .evening, sun) == 212, "dragging one that follows the sun changes its distance from it")
let june = Sun(rise: 325, set: 1231); check(m.start(of: .evening, june) == 1231 + 60 - 840, "and it moves along with the sun")
m = plan; m.move(.night, to: 700, sun); check(m.start(of: .night, sun) == m.start(of: .late, sun) - 15, "a start stops at its neighbor")
m.setFade(.night, 120, sun); check(m.night.fade == 15, "a fade stops at the next start"); m = plan; m.setFade(.evening, 500, sun); check(m.evening.fade == 120, "a fade is two hours at most")
m = plan; m.follow(.evening, sun: false, sun); check(m.evening.minute == 992 && m.start(of: .evening, sun) == plan.start(of: .evening, sun), "switching to the clock keeps the time")
m.follow(.evening, sun: true, sun); check(m == { var x = plan; x.evening.minute = 992; return x }(), "switching back follows the sun again")
m = plan; m.evening.offset = 300; check(zip(m.starts(sun), m.starts(sun).dropFirst()).allSatisfy { $1 - $0 >= 15 }, "parts keep their order when the sun moves one")
var holds = true
for p in Period.allCases { for t in stride(from: -100, to: 1300, by: 7) { m = plan; m.move(p, to: t, sun); let s = m.starts(sun)
    if zip(s, s.dropFirst()).contains(where: { $1 - $0 < 13 }) || s[3] > 1170 { holds = false } } }
check(holds, "dragging never reorders parts")

// MARK: Behavior

let evening = at(20), night = at(23), noon = at(12)
var s = Settings(); let fresh = s
let warmest = Spectrum.position(kelvin: 2700)
check(abs(Spectrum.kelvin(plan.evening.look.position) - 2700) < 0.01 && plan.evening.look == Look(warmest) && plan.night.look == Look(warmest, white: 0.9), "evening and night have Night Shift's warmest color")
func same(_ s: Settings) -> Bool { s.schedule == fresh.schedule && s.yellow == fresh.yellow && s.red == fresh.red }
check(s.look(at: evening) == plan.evening.look && s.look(at: noon) == .daylight, "the schedule decides the look")
check(s.look(at: noon, preview: .late) == plan.late.look && s.subject(at: noon, preview: .late) == .part(.late), "picking another part previews it")
s.use(.red); check(s.look(at: evening) == s.red && s.subject(at: evening) == .red && s.isChanged, "R uses its look")
s.warm(by: 0.05, at: evening); check(abs(s.look(at: evening).position - 0.85) < 1e-9 && same(s), "] warms without changing the saved look")
s.use(.yellow); check(s.look(at: evening) == s.yellow, "Y uses its look, without what ] did"); s.use(.day); check(s.look(at: evening) == .daylight && s.subject(at: evening) == .part(.day), "D is the daytime look")
s.toggleOn(at: evening); check(!s.isOn && s.look(at: evening) == .daylight, "E turns off"); s.toggleOn(at: evening); check(s.isOn && !s.isChanged && s.look(at: evening) == plan.evening.look, "E again returns to the schedule")
let late = at(23, 55)
s.toggleShift(at: late); check(plan.late.look.shift > 0 && s.look(at: late).shift == 0 && s.look(at: late).position == plan.late.look.position, "B turns blue light shift off and keeps the warmth")
s.toggleShift(at: late); check(s == fresh, "B again puts it back"); s.toggleShift(at: noon); check(s.look(at: noon).shift == 0.8, "B turns it on where the look has none"); s.toggleShift(at: noon); check(s == fresh, "and off again")
for key in 0..<5 { var x = Settings(); x.toggleOn(at: night); [{ x.use(.red) }, { x.use(.day) }, { x.warm(by: 0.05, at: night) }, { x.warm(by: -0.05, at: night) }, { x.toggleShift(at: night) }][key](); check(x.isOn && same(x), "shortcut \(key) turns Ember on when it was off") }
s = fresh; for _ in 0..<40 { s.warm(by: 0.05, at: evening) }; check(s.look(at: evening).position == 1, "] stops at pure red"); s.warm(by: -0.05, at: evening); check(abs(s.look(at: evening).position - 0.95) < 1e-9, "and [ works right away after that")
for _ in 0..<40 { s.warm(by: -0.05, at: evening) }; check(s.look(at: evening).position == 0 && same(s), "[ stops at daylight"); s.resume(); check(s == fresh, "the next part of the day undoes shortcuts")
s.edit(at: evening, preview: nil) { $0.position = 0.5 }; check(s.schedule.evening.look.position == 0.5 && s.schedule.night == fresh.schedule.night, "a slider changes the current part")
s.edit(at: evening, preview: .late) { $0.white = 0.1 }; check(s.schedule.late.look.white == 0.6, "or the one picked, within limits")
s = fresh; s.use(.yellow); s.edit(at: evening, preview: nil) { $0.shift = 0.9 }; check(s.yellow.shift == 0.9 && s.schedule == fresh.schedule && s.held == .yellow, "or the set point in use")
s = fresh; s.warm(by: 0.05, at: evening); s.edit(at: evening, preview: nil) { $0.white = 0.7 }; check(s.schedule.evening.look.position == warmest && abs(s.look(at: evening).position - warmest - 0.05) < 1e-9, "a temporary change isn't saved with another slider")
s.edit(at: evening, preview: nil) { $0.position = 0.6 }; check(s.nudge == 0 && s.look(at: at(20, 0, s.schedule)).position == 0.6, "moving that slider replaces it")
s = fresh; s.toggleSchedule(at: evening); check(!s.schedule.enabled && s.look(at: night) == plan.evening.look && s.look(at: noon) == plan.evening.look, "without a schedule the look stays"); s.toggleSchedule(at: night); check(s.look(at: night) == night.look, "and follows it again")
s = fresh; check(s.appearance(of: plan.late.look, systemIsDark: false).flip == 0, "light screens aren't flipped unless asked")
s.toggleInvert(systemIsDark: false); check(s.invert == .auto && s.appearance(of: plan.late.look, systemIsDark: false).flip == 1 && s.appearance(of: .daylight, systemIsDark: false).flip == 0 && s.appearance(of: plan.late.look, systemIsDark: true).flip == 0, "flipping leaves daytime and dark mode alone")
s = fresh; s.toggleInvert(systemIsDark: true); check(s.invert == .always, "flip in dark mode"); s.toggleInvert(systemIsDark: true); check(s.invert == .auto, "flip back returns to auto")

// MARK: Saving

s = fresh; s.use(.red); s.warm(by: 0.05, at: evening); s.toggleShift(at: evening); s.schedule.evening.offset = 25
check(try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(s)) == s, "settings survive saving")
func load(_ json: String) throws -> Settings { try JSONDecoder().decode(Settings.self, from: Data(json.utf8)) }
let v30 = #"{"schedule":{"evening":{"minute":1045,"look":{"position":0.24,"blocksBlue":false}},"enabled":true,"night":{"minute":1275,"look":{"position":0.47,"blocksBlue":true}},"day":{"minute":420,"look":{"position":0.02,"blocksBlue":false}}},"hues":0.52,"invert":"auto","points":{"yellow":0.46,"red":0.7,"ember":0.97},"last":{"position":0.02,"blocksBlue":false},"manual":{"position":0.89,"blocksBlue":true},"isOn":true,"filterStrength":0.6}"#
var old = try load(v30)
check(old.schedule.evening.minute == 1045 && !old.schedule.evening.followsSun && old.schedule.evening.look == Look(0.24) && old.schedule.night.look == Look(0.47, shift: 0.6) && old.schedule.day.look == Look(0.02), "version 3.0 schedule carries over")
check(old.schedule.late.minute == 1365 && old.schedule.late.look == Look(0.97, shift: 0.6) && old.yellow == Look(0.46) && old.red == Look(0.7, shift: 0.6) && old.invert == .auto && !old.isChanged, "its points carry over, ember as the late look")
old = try load(v30.replacingOccurrences(of: "\"enabled\":true", with: "\"enabled\":false")); check(!old.schedule.enabled && old.look(at: noon) == old.schedule.late.look, "without a schedule, the closest look is used")
let v10 = #"{"neutral":0.0165,"rangeLow":0,"enabled":false,"invert":"auto","rangeHigh":0.796,"strength":1,"brightness":0.9}"#
old = try load(v10)
check(!old.isOn && !old.schedule.enabled && old.schedule.late.look.position > 0.97, "version 1.0 settings carry over")
let v11 = #"{"enabled":true,"mode":"warm","temperature":3000,"warmBrightness":0.8,"rangeLow":0,"rangeHigh":0.6,"neutral":0,"brightness":0.7,"strength":1,"invert":"never","schedule":{"enabled":true,"day":{"minute":400,"temperature":5500},"evening":{"minute":1100,"mode":"warm","temperature":3400},"night":{"minute":1300,"mode":"red","temperature":1900}}}"#
old = try load(v11)
check(abs(Spectrum.kelvin(old.yellow.position) - 3000) < 1 && old.schedule.enabled && old.schedule.day.look == .daylight
    && abs(Spectrum.kelvin(old.schedule.evening.look.position) - 3400) < 1 && old.schedule.night.look == Look(1, shift: 1)
    && old.invert == .never, "version 1.1 settings carry over")
let v23 = #"{"schedule":{"day":{"look":{"brightness":1,"position":0.047},"minute":420},"enabled":true,"night":{"look":{"brightness":1,"position":0.77},"minute":1275},"evening":{"look":{"brightness":1,"position":0.318},"minute":1050}},"lastEmber":0.77,"isOn":true,"lastWasEmber":false,"invert":"auto","hues":0.46,"lastWarm":0.318,"manual":{"brightness":1,"position":0.889}}"#
old = try load(v23)
check(old.schedule.late.look == Look(1, shift: 1) && old.red == Look(0.77, shift: 1) && old.yellow == Look(0.318) && old.schedule.night.look == Look(0.77, shift: 1)
    && old.schedule.evening.look == Look(0.318), "version 2.3 settings carry over")

// MARK: History

var h = History(); let t0 = Date(timeIntervalSince1970: 0)
for i in 0..<300 { h.add(.user, "Edit night warmth", "\(i / 3)", at: t0.addingTimeInterval(Double(i) / 60)) }
check(h.entries.count == 1 && h.entries[0].text == "99", "a slider drag is one entry, with where it ended")
h.add(.user, "Edit night white level", "1", at: t0.addingTimeInterval(5)); h.add(.user, "Edit night white level", "2", at: t0.addingTimeInterval(9))
check(h.entries.count == 3, "other sliders and later drags are their own")
for i in 0..<5000 { h.add(.system, i % 2 == 0 ? "Mac" : "Displays changed", "\(i)", at: t0.addingTimeInterval(Double(10 + i * 10))) }
check(h.entries.count == 53 && h.entries[0].subject == "Edit night warmth", "waking up all night doesn't push out what the user did")
for i in 0..<5000 { h.add(.user, "Shortcut \(i % 7)", "x", at: t0.addingTimeInterval(Double(60000 + i))) }
check(h.entries.count == 150, "it never holds more than 150 entries")
h = History(); for _ in 0..<9 { h.add(.system, "Display color", "put back") }
check(h.entries.count == 1 && h.lines()[0].hasSuffix("(9 times)"), "repeats are counted")
check(try JSONDecoder().decode(History.self, from: JSONEncoder().encode(h)) == h, "history survives saving")

print(failures == 0 ? "All checks passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
