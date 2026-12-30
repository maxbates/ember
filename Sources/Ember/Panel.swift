import AppKit
import SwiftUI

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The window that drops down from the menu bar icon.
@MainActor
final class PanelController {
    let window: NSPanel
    private let model: AppModel
    private var monitors: [Any] = []
    private var spaceObserver: Any?
    private(set) var isOpen = false

    init(model: AppModel) {
        self.model = model
        window = KeyPanel(contentRect: NSRect(origin: .zero, size: CanvasView.size),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        window.level = .panel
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.title = "Ember"
        window.contentView = NSHostingView(rootView: CanvasView(model: model))
        model.closePanel = { [weak self] in self?.close() }
    }

    func toggle(under button: NSStatusBarButton) {
        isOpen ? close() : open(under: button)
    }

    private func open(under button: NSStatusBarButton) {
        guard let anchor = button.window?.frame, let screen = button.window?.screen ?? NSScreen.main else { return }
        let size = CanvasView.size, area = screen.visibleFrame
        let x = min(max(anchor.midX - size.width / 2, area.minX + 8), area.maxX - size.width - 8)
        let y = max(min(anchor.minY, area.maxY) - size.height - 6, area.minY + 8)
        let end = NSRect(origin: NSPoint(x: x.rounded(), y: y.rounded()), size: size)

        if let space = screen.colorSpace, space.colorSpaceModel == .rgb {
            window.colorSpace = space
            Theme.displaySpace = space
        }
        isOpen = true
        button.highlight(true)
        model.panelOpened()
        window.setFrame(end.offsetBy(dx: 0, dy: reduceMotion ? 0 : 8), display: true)
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        FrontSpace.add(window)
        window.makeFirstResponder(nil)
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.18
            c.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
            window.animator().setFrame(end, display: true)
        }
        watch(button)
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let spaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(spaceObserver) }
        button?.highlight(false)
        model.panelClosed()
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.12
            window.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated { if !self.isOpen { self.window.orderOut(nil) } }
        }
    }

    private weak var button: NSStatusBarButton?
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func watch(_ button: NSStatusBarButton) {
        self.button = button
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        // Clicks in other apps. Watching the mouse needs no permission.
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { [weak self] event in
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                if event.type == .flagsChanged {
                    let held = event.modifierFlags.isSuperset(of: [.control, .option, .command])
                    if held != self.model.shortcutKeysHeld { self.model.shortcutKeysHeld = held }
                } else if event.keyCode == 53 { // Escape
                    self.close()
                    return true
                }
                return false
            }
            return handled ? nil : event
        } as Any)
        spaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }
}
