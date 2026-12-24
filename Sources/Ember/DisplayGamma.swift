import CoreGraphics
import EmberCore
import Foundation

/// Scales each display's gamma tables, which act on everything it shows, including the mouse
/// pointer and the lock screen. macOS restores them by itself if the app quits or crashes.
@MainActor
final class DisplayGamma {
    private struct Tables { var r, g, b: [CGGammaValue] }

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
            MainActor.assumeIsolated { self?.write(onlyIfChanged: true) }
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

    private func readOriginals() {
        originals = [:]
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return }
        for id in ids.prefix(Int(count)) { originals[id] = read(id) }
    }

    private func write(onlyIfChanged: Bool = false) {
        guard let k = gains else { return }
        for (id, own) in originals {
            let want = Tables(r: own.r.map { $0 * k.r }, g: own.g.map { $0 * k.g }, b: own.b.map { $0 * k.b })
            if onlyIfChanged, let now = read(id) {
                let pairs = [(now.r, want.r), (now.g, want.g), (now.b, want.b)]
                if pairs.allSatisfy({ abs(($0.max() ?? 0) - ($1.max() ?? 0)) < 0.002 }) { continue }
            }
            CGSetDisplayTransferByTable(id, UInt32(want.r.count), want.r, want.g, want.b)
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
