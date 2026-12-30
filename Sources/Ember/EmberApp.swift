import AppKit
import Combine
import EmberCore

@main
enum Main {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = AppModel()
    private(set) lazy var panel = PanelController(model: model)
    private(set) var statusItem: NSStatusItem!
    private var iconUpdates: AnyCancellable?

    /// Two copies would tint the screen twice, so the newest one takes over. Waits for the others to
    /// quit, since they undo their changes to the display as they go.
    private func replaceOtherCopies() {
        guard let own = Bundle.main.bundleIdentifier,
              ProcessInfo.processInfo.environment["EMBER_CAPTURABLE"] == nil else { return }
        let others = [own, "local.ember.app"].flatMap(NSRunningApplication.runningApplications)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        others.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(2)
        while others.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        replaceOtherCopies()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePanel)
        statusItem.button?.sendAction(on: .leftMouseDown)
        model.start()
        iconUpdates = model.$shown.map { (max($0.position, $0.shift * 0.3) * 20).rounded() / 20 }.removeDuplicates()
            .sink { [weak self] in self?.statusItem.button?.image = MenuBarIcon.image(position: $0) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Log.system("Quit", "")
        Log.save()
    }

    /// Opening the app again from Finder shows the panel, in case the icon is hidden by the notch.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !panel.isOpen { togglePanel() }
        return false
    }

    @objc private func togglePanel() {
        if let button = statusItem.button { panel.toggle(under: button) }
    }
}

/// A ring whose core grows as the screen moves from daylight to ember.
enum MenuBarIcon {
    static func image(position: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: rect.insetBy(dx: 2.25, dy: 2.25))
            ring.lineWidth = 1.5
            ring.stroke()
            if position > 0 {
                let r = 1.5 + 3 * position
                NSBezierPath(ovalIn: NSRect(x: rect.midX - r, y: rect.midY - r, width: r * 2, height: r * 2)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = position > 0 ? "Ember, \(Spectrum.name(position))" : "Ember, off"
        return image
    }
}
