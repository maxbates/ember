import CoreGraphics
import EmberCore
import Foundation

/// Scales each display's gamma tables, which act on everything it shows, including the mouse
/// pointer and the lock screen. macOS restores them by itself if the app quits or crashes.
@MainActor
final class DisplayGamma {
    private struct Tables { var r, g, b: [CGGammaValue] }

    /// Told when a display's color had to be put right, for bug reports.
    var note: ((String) -> Void)?

    /// nil leaves displays alone.
    private var gains: RGB?
    private var timer: Timer?
    /// Each display's own calibration, which the gains apply to.
    private var originals: [CGDirectDisplayID: Tables] = [:]

    func set(_ new: RGB?) {
        guard new != gains else { return }
        let wasOff = gains == nil
        gains = new
        guard new != nil else {
            timer?.invalidate()
            timer = nil
            CGDisplayRestoreColorSyncSettings()
            return
        }
        if wasOff { readOriginals() }
        write()
        guard timer == nil else { return }
        // Other apps and display changes can reset the tables.
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.readOriginals(onlyMissing: true)
                self?.write(onlyIfChanged: true)
            }
        }
        timer?.tolerance = 0.3
    }

    /// Call after displays change, which resets their tables.
    func refresh() {
        guard gains != nil else { return }
        CGDisplayRestoreColorSyncSettings()
        readOriginals()
        write()
    }

    /// While displays sleep, macOS lists none of them. So this keeps what it knows about displays it
    /// can't read now, and the timer looks for ones that are missing. Otherwise a display that changes
    /// during sleep would never get its color back.
    private func readOriginals(onlyMissing: Bool = false) {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return }
        for id in ids.prefix(Int(count)) where !onlyMissing || originals[id] == nil {
            guard let own = read(id) else { continue }
            originals[id] = own
            if onlyMissing { note?("found a display that was missing") }
        }
    }

    private func write(onlyIfChanged: Bool = false) {
        guard let k = gains else { return }
        for (id, own) in originals {
            let want = Tables(r: own.r.map { $0 * k.r }, g: own.g.map { $0 * k.g }, b: own.b.map { $0 * k.b })
            if onlyIfChanged, let now = read(id) {
                let pairs = [(now.r, want.r), (now.g, want.g), (now.b, want.b)]
                if pairs.allSatisfy({ abs(($0.max() ?? 0) - ($1.max() ?? 0)) < 0.002 }) { continue }
                note?("was reset by something else, put back")
            }
            CGSetDisplayTransferByTable(id, UInt32(want.r.count), want.r, want.g, want.b)
        }
    }

    /// What each display should do to white, and what it does.
    var status: [String] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &count)
        func text(_ r: Float, _ g: Float, _ b: Float) -> String { String(format: "%.3f %.3f %.3f", r, g, b) }
        let want = gains.map { text($0.r, $0.g, $0.b) } ?? "unchanged"
        return ids.prefix(Int(count)).enumerated().map { i, id in
            let has = read(id).map { text($0.r.max() ?? 0, $0.g.max() ?? 0, $0.b.max() ?? 0) } ?? "unreadable"
            return "Display \(i + 1): white should be \(want), is \(has)" + (gains != nil && originals[id] == nil ? ", own table MISSING" : "")
        }
    }

    private func read(_ id: CGDirectDisplayID) -> Tables? {
        let size = CGDisplayGammaTableCapacity(id)
        guard size > 0 else { return nil }
        var r = [CGGammaValue](repeating: 0, count: Int(size)), g = r, b = r
        var n: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, size, &r, &g, &b, &n) == .success, n > 0 else { return nil }
        let c = Int(n)
        return Tables(r: Array(r.prefix(c)), g: Array(g.prefix(c)), b: Array(b.prefix(c)))
    }
}
