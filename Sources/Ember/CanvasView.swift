import EmberCore
import SwiftUI

/// The whole app on one surface. What's on now is at the top. Below it, the left side picks a look and
/// the right side edits the one that's picked. Nothing appears, disappears or changes size.
struct CanvasView: View {
    @ObservedObject var model: AppModel
    static let size = CGSize(width: 744, height: 528)

    private static let column: CGFloat = 339
    private var theme: Theme { Theme(model.shown) }
    private var settings: EmberCore.Settings { model.settings }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            HStack(alignment: .top, spacing: 26) {
                VStack(alignment: .leading, spacing: 0) {
                    setPoints
                    schedule.padding(.top, 24)
                }
                .frame(width: Self.column, alignment: .leading)
                editor
            }
            .padding(.top, 14)
            footer
        }
        .font(.system(size: 13))
        .foregroundStyle(theme.primary)
        .padding(EdgeInsets(top: 20, leading: 20, bottom: 14, trailing: 20))
        .frame(width: Self.size.width, height: Self.size.height, alignment: .top)
        .background(theme.background)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .environment(\.theme, theme)
        .environment(\.shortcutKeysHeld, model.shortcutKeysHeld)
    }

    // MARK: What's on now

    private var header: some View {
        VStack(spacing: 2) {
            HStack(spacing: 10) {
                Text(settings.isOn || model.preview != nil ? name : "Off").font(.system(size: 26, weight: .semibold)).tracking(-0.4)
                Spacer()
                KeyCap(.power)
                Toggle(isOn: Binding(get: { settings.isOn }, set: { _ in model.perform(.power) })) {}
                    .toggleStyle(Slide()).fixedSize().accessibilityLabel("Ember")
            }
            .frame(height: 30)
            HStack {
                Text(status).foregroundStyle(theme.secondary).lineLimit(1)
                Spacer()
                if model.preview != nil {
                    pill("Back to now", action: model.backToNow)
                } else if settings.isOn, settings.isChanged {
                    pill(settings.schedule.enabled ? "Resume schedule" : "Reset", action: model.resume)
                }
            }
            .frame(height: 28)
        }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).fontWeight(.medium).padding(.horizontal, 10).frame(height: 26)
                .background(theme.control, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(QuietButton())
    }

    private var name: String {
        switch model.subject {
        case .part(let p): p.name
        case .yellow: "Yellow"
        case .red: "Red"
        }
    }

    private var status: String {
        if !BackdropFilter.isSupported { return "This version of macOS isn't supported yet" }
        if model.fluxIsRunning { return "Quit f.lux to avoid a double tint" }
        let s = settings.schedule
        if let p = model.preview {
            return s.enabled ? "Previewing. Starts at \(time(of: p))" : "Previewing"
        }
        guard settings.isOn else { return s.enabled ? "Turn on to return to \(model.now.period.name)" : "Colors are unchanged" }
        var changes = ""
        if settings.nudge != 0 { changes += settings.nudge > 0 ? ", warmer" : ", less warm" }
        if let on = settings.shiftSwitch { changes += on ? ", blue light shift on" : ", blue light shift off" }
        guard s.enabled else { return "Schedule is off" + changes }
        let next = s.following(model.now.period)
        return (settings.isChanged ? "Until " : "Then ") + "\(next.name) at \(time(of: next))" + changes
    }

    private func time(of p: Period) -> String { Schedule.minute(at: settings.schedule.start(of: p, model.now.sun)).asTime }

    // MARK: Picking

    private func title(_ s: String) -> some View { Text(s).font(.system(size: 15, weight: .semibold)) }

    private func tile<Label: View>(_ on: Bool, height: CGFloat, action: @escaping () -> Void, @ViewBuilder label: () -> Label) -> some View {
        Button(action: action) {
            label()
                .foregroundStyle(on ? theme.background : theme.primary)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(on ? theme.primary : theme.tile, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(QuietButton())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var setPoints: some View {
        VStack(spacing: 8) {
            HStack {
                title("Set points")
                Spacer()
                Text(settings.schedule.enabled ? "Until the next change" : "").foregroundStyle(theme.secondary)
            }
            .frame(height: 22)
            HStack(spacing: 6) {
                setPoint("Day", .day, .day)
                setPoint("Yellow", .yellow, .yellow)
                setPoint("Red", .red, .red)
                HStack(spacing: 4) {
                    tile(false, height: 34) { model.perform(.less) } label: { KeyCap(.less) }.accessibilityLabel("Less warm").help("Less warm")
                    tile(false, height: 34) { model.perform(.more) } label: { KeyCap(.more) }.accessibilityLabel("Warmer").help("Warmer")
                }
                .frame(width: 72)
            }
        }
    }

    private func setPoint(_ name: String, _ point: SetPoint, _ key: Shortcut) -> some View {
        let on = settings.held == point && settings.isOn && model.preview == nil
        return tile(on, height: 34) { model.perform(key) } label: {
            HStack(spacing: 5) { KeyCap(key, active: on); Text(name).fontWeight(.medium) }
        }
    }

    private var schedule: some View {
        let s = settings.schedule
        return VStack(spacing: 0) {
            Switch(title: "Follow schedule", isOn: s.enabled, isHeading: true, action: model.toggleSchedule).frame(height: 22)
            VStack(spacing: 10) {
                DayMap(model: model, width: Self.column)
                HStack(spacing: 6) {
                    ForEach([Period.day, .evening, .night, .late], id: \.self) { p in
                        let on = model.subject == .part(p) && !(settings.held == .day && model.preview == nil)
                        tile(on, height: 48) { model.pick(p) } label: {
                            VStack(spacing: 2) {
                                Text(p.name).fontWeight(.medium)
                                Text(summary(p)).font(.system(size: 11)).lineLimit(1).minimumScaleFactor(0.8)
                                    .foregroundStyle(on ? theme.background : theme.secondary)
                            }
                        }
                    }
                }
            }
            .padding(.top, 8)
            .opacity(s.enabled ? 1 : 0.4)
        }
    }

    private func summary(_ p: Period) -> String {
        let part = settings.schedule[p]
        guard part.followsSun else { return time(of: p) }
        let m = part.offset, name = p.sunEvent.capitalized
        return m == 0 ? name : "\(name) \(m > 0 ? "+" : "−")\(abs(m))m"
    }

    // MARK: Editing

    private var editor: some View {
        let l = model.edited
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Edit \(name)").font(.system(size: 17, weight: .semibold))
                Spacer()
                if model.preview == nil, let key { Text("Saved to \(key)").foregroundStyle(theme.secondary) }
            }
            .frame(height: 24)
            timing.frame(height: 64, alignment: .top).padding(.top, 6)
            slider("Warmth", warmth(l.position), l.position) { v in model.edit { $0.position = v } } track: {
                Picture.strip { Spectrum.white($0) }
            }
            VStack(alignment: .leading, spacing: 7) {
                label("Blue light shift", l.shift > 0 ? percent(l.shift) : "Off", .shift)
                spectrum(l)
                bar("Blue light shift", percent(l.shift), l.shift) { v in model.edit { $0.shift = v } } track: {
                    // What a blue becomes with more shift
                    Picture(width: 40, height: 1, colors: (0..<40).flatMap { Look(shift: Double($0) / 39).paint([.hue(228)]) })
                }
            }
            .padding(.top, 13)
            let range = Look.whiteRange, span = range.upperBound - range.lowerBound
            slider("White level", percent(l.white), (l.white - range.lowerBound) / span) { v in model.edit { $0.white = range.lowerBound + v * span } } track: {
                Picture(width: 60, height: 1, colors: l.paint((0..<60).map { let v = Float($0) / 59; return RGB(v, v, v) }))
            }
            .padding(.top, 13)
        }
        .padding(EdgeInsets(top: 14, leading: 18, bottom: 16, trailing: 18))
        .frame(width: Self.column)
        .background(alignment: .topLeading) {
            ZStack(alignment: .topLeading) {
                // Points at the row with the highlighted button.
                RoundedRectangle(cornerRadius: 2).frame(width: 14, height: 14).rotationEffect(.degrees(45))
                    .offset(x: -7, y: (isSetPoint ? 47 : 300) - 7)
                    .animation(.snappy(duration: 0.2), value: isSetPoint)
                RoundedRectangle(cornerRadius: 14, style: .continuous)
            }
            .foregroundStyle(theme.card)
        }
    }

    private var isSetPoint: Bool { settings.held != nil && model.preview == nil }
    private var key: String? {
        switch settings.held {
        case .day: Shortcut.day.key
        case .yellow: Shortcut.yellow.key
        case .red: Shortcut.red.key
        case nil: nil
        }
    }

    @ViewBuilder private var timing: some View {
        if case .part(let p) = model.subject {
            let part = settings.schedule[p], fade = settings.schedule.fade(of: p, model.now.sun)
            VStack(spacing: 4) {
                HStack(spacing: 8) {
                    Text("Starts")
                    Spacer()
                    if part.followsSun { locationButton(p) }
                    Text(starts(p)).foregroundStyle(theme.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                    HStack(spacing: 0) {
                        choice(p.sunEvent.capitalized, part.followsSun) { model.follow(p, sun: true) }
                        choice("Time", !part.followsSun) { model.follow(p, sun: false) }
                    }
                    .padding(2)
                    .background(theme.control.opacity(0.6), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .frame(height: 28)
                HStack(spacing: 8) {
                    Text("Fade in over")
                    Spacer()
                    Text(fade == 0 ? "Instant" : fade.asDuration).foregroundStyle(theme.secondary).monospacedDigit()
                    TrackSlider(name: "Fade in over", valueText: fade.asDuration, value: Double(fade) / Double(Schedule.longestFade), height: 18, step: 5.0 / 120) {
                        let m = Int(($0 * Double(Schedule.longestFade)).rounded())
                        if model.preview == nil, settings.held == nil { model.pick(p) }
                        model.setFade(p, m)
                    } track: {
                        theme.control.frame(height: 4).clipShape(Capsule())
                    }
                    .frame(width: 128)
                }
                .frame(height: 28)
            }
        } else {
            Text("Press \(key ?? "") at any time to use this look." + (settings.schedule.enabled ? " It stays until the next part of your schedule." : ""))
                .foregroundStyle(theme.secondary).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func starts(_ p: Period) -> String {
        let m = settings.schedule[p].offset
        guard settings.schedule[p].followsSun, m != 0 else { return time(of: p) }
        return "\(abs(m).asDuration) \(m > 0 ? "after" : "before"), \(time(of: p))"
    }

    private func locationButton(_ p: Period) -> some View {
        let (icon, help) = switch model.locationState {
        case .off: ("location", "The \(p.sunEvent) time is estimated from your time zone. Click to use this Mac's location instead.")
        case .searching: ("location", "Finding this Mac's location. Click to stop.")
        case .on: ("location.fill", "Using this Mac's location. Click to go back to an estimate from your time zone.")
        case .denied: ("location.slash", "To use this Mac's location, allow it for Ember in System Settings > Privacy & Security > Location Services.")
        }
        return Button(action: model.toggleExactLocation) {
            Image(systemName: icon).font(.system(size: 11)).foregroundStyle(theme.secondary).frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(QuietButton())
        .help(help)
        .accessibilityLabel("Exact location").accessibilityHint(help)
    }

    private func choice(_ name: String, _ on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(name).fixedSize().padding(.horizontal, 9).frame(height: 22)
                .background(on ? theme.secondary.opacity(0.45) : .clear, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(QuietButton())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// Every hue above, and what it becomes below.
    private func spectrum(_ l: Look) -> some View {
        let hues = (0..<120).map { RGB.hue(Double($0) / 119 * 330) }
        return VStack(spacing: 2) {
            Picture(width: 120, height: 1, colors: hues).frame(height: 15)
            Picture(width: 120, height: 1, colors: l.paint(hues)).frame(height: 21)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel("Every color, and what it becomes")
    }

    private func label(_ name: String, _ value: String, _ key: Shortcut? = nil) -> some View {
        HStack(spacing: 6) {
            Text(name)
            if let key { KeyCap(key) }
            Spacer()
            Text(value).foregroundStyle(theme.secondary).monospacedDigit()
        }
        .frame(height: 18)
    }

    private func bar(_ name: String, _ text: String, _ value: Double, set: @escaping (Double) -> Void, @ViewBuilder track: () -> some View) -> some View {
        TrackSlider(name: name, valueText: text, value: value, set: set) {
            track()
        }
    }

    private func slider(_ name: String, _ text: String, _ value: Double, set: @escaping (Double) -> Void, @ViewBuilder track: () -> some View) -> some View {
        VStack(spacing: 6) {
            label(name, text)
            bar(name, text, value, set: set, track: track)
        }
    }

    private func percent(_ v: Double) -> String { "\(Int((v * 100).rounded()))%" }
    private func warmth(_ p: Double) -> String {
        if p < 0.005 { return "Daylight" }
        if p <= Spectrum.candlelight { return "\((Int((Spectrum.kelvin(p) / 50).rounded()) * 50).formatted()) K" }
        return p < 0.7 ? "Amber" : p < 0.92 ? "Red" : "Deep red"
    }

    // MARK: The rest

    private var footer: some View {
        VStack(spacing: 10) {
            theme.line.frame(height: 1)
            HStack(spacing: 26) {
                Switch(title: "Flip light screens to dark", isOn: model.isFlipped, shortcut: .flip) { model.perform(.flip) }
                Switch(title: "Open at login", isOn: model.launchesAtLogin) { model.setLaunchAtLogin(!model.launchesAtLogin) }
            }
            HStack(spacing: 5) {
                Text("Hold")
                ForEach(["⌃", "⌥", "⌘"], id: \.self) { KeyCap(symbol: $0) }
                Text("with a key to use a shortcut from any app.")
                Spacer()
                Button("Report a problem", action: model.report).buttonStyle(QuietButton())
                    .help("Opens a GitHub issue in your browser with Ember's recent actions filled in")
                Text("·").accessibilityHidden(true)
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(QuietButton())
            }
            .font(.system(size: 12)).foregroundStyle(theme.secondary)
        }
        .padding(.top, 14)
    }
}
