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

    private let space: CGColorSpace

    init(screen: NSScreen) {
        space = screen.colorSpace?.cgColorSpace ?? CGColorSpace(name: CGColorSpace.displayP3)!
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

    func apply(_ p: Pipeline, table pixels: Data?) {
        let table = pixels.flatMap { BackdropFilter.filter(pixels: $0, space: space) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base?.isHidden = p.base.isEmpty && table == nil
        base?.filters = table.map { [$0] } ?? BackdropFilter.filters(p.base)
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

    private var shown: Pipeline?

    func show(_ pipeline: Pipeline) {
        guard windows.isEmpty || pipeline != shown else { return }
        shown = pipeline
        let table = pipeline.table().map(BackdropFilter.pixels(table:))
        if windows.isEmpty {
            windows = NSScreen.screens.map(OverlayWindow.init)
            windows.forEach { $0.apply(pipeline, table: table); $0.orderFrontRegardless(); FrontSpace.add($0) }
        } else {
            windows.forEach { $0.apply(pipeline, table: table) }
        }
    }

    var status: String { "\(windows.count) of \(NSScreen.screens.count) displays" }

    func hide() {
        windows.forEach { $0.close() }
        windows = []
    }
}
