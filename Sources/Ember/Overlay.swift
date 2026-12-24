import AppKit
import EmberCore

extension NSWindow.Level {
    /// Above the menu bar, menus, the Dock and full-screen apps.
    static let filter = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
    /// Ember's own panel isn't filtered. It draws in colors that are already safe.
    static let panel = NSWindow.Level(rawValue: filter.rawValue + 1)
}

/// A click-through window covering one display.
private final class OverlayWindow: NSWindow {
    private let base = BackdropFilter.makeLayer()
    private let tint = BackdropFilter.makeLayer()
    private let finish = BackdropFilter.makeLayer()

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        animationBehavior = .none
        level = .filter
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        // Screenshots and shared screens keep their real colors.
        sharingType = .none
        // For testing: visible to screen capture, and below a normal copy of Ember.
        if ProcessInfo.processInfo.environment["EMBER_CAPTURABLE"] != nil {
            sharingType = .readOnly
            level = NSWindow.Level(rawValue: level.rawValue - 1)
        }

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.layer = CALayer()
        view.wantsLayer = true
        for layer in [base, tint, finish].compactMap({ $0 }) {
            layer.frame = view.bounds
            view.layer?.addSublayer(layer)
        }
        contentView = view
        setFrame(screen.frame, display: false)
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func apply(_ p: Pipeline) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base?.isHidden = p.base.isEmpty
        base?.filters = BackdropFilter.filters(p.base)
        tint?.isHidden = p.tint.isEmpty
        tint?.filters = BackdropFilter.filters(p.tint)
        tint?.opacity = p.strength
        finish?.isHidden = p.finish.isEmpty
        finish?.filters = BackdropFilter.filters(p.finish)
        CATransaction.commit()
    }
}

@MainActor
final class OverlayController {
    private var windows: [OverlayWindow] = []

    func show(_ pipeline: Pipeline) {
        if windows.isEmpty {
            windows = NSScreen.screens.map(OverlayWindow.init)
            windows.forEach { $0.apply(pipeline); $0.orderFrontRegardless(); FrontSpace.add($0) }
        } else {
            windows.forEach { $0.apply(pipeline) }
        }
    }

    func hide() {
        windows.forEach { $0.close() }
        windows = []
    }
}
