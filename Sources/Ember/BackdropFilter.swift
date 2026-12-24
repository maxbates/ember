import AppKit
import EmberCore

/// Private Core Animation classes that let a window recolor whatever is behind it. macOS uses
/// them for its own translucent windows. The window server does the work, so no pixels reach
/// this app and no screen recording permission is needed.
enum BackdropFilter {
    private static let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type
    private static let filterClass: NSObject.Type? = {
        guard let c = NSClassFromString("CAFilter") as? NSObject.Type,
              c.responds(to: NSSelectorFromString("filterWithType:")) else { return nil }
        return c
    }()

    /// False if a macOS update removed what Ember depends on.
    static let isSupported = layerClass?.instancesRespond(to: NSSelectorFromString("setWindowServerAware:")) == true
        && filterClass != nil

    static func makeLayer() -> CALayer? {
        guard isSupported, let layer = layerClass?.init() else { return nil }
        layer.setValue(true, forKey: "windowServerAware")
        return layer
    }

    /// The window server merges neighboring matrices into one, which skips the clamping to
    /// 0...1 that `Pipeline` relies on. A do-nothing curve between them prevents that.
    static func filters(_ matrices: [ColorMatrix]) -> [NSObject] {
        matrices.enumerated().flatMap { i, m in
            (i == 0 ? [] : [identityCurve()]) + [filter(m)]
        }.compactMap { $0 }
    }

    private static func make(_ type: String) -> NSObject? {
        filterClass?.perform(NSSelectorFromString("filterWithType:"), with: type)?
            .takeUnretainedValue() as? NSObject
    }

    private static func identityCurve() -> NSObject? {
        let f = make("curves")
        for key in ["inputRedValues", "inputGreenValues", "inputBlueValues", "inputAlphaValues", "inputValues"] {
            f?.setValue([0, 1.0 / 3, 2.0 / 3, 1], forKey: key)
        }
        return f
    }

    private static func filter(_ matrix: ColorMatrix) -> NSObject? {
        guard let f = make("colorMatrix") else { return nil }
        let type = "{CAColorMatrix=" + String(repeating: "f", count: 20) + "}"
        let value = matrix.m.withUnsafeBytes { NSValue(bytes: $0.baseAddress!, objCType: type) }
        f.setValue(value, forKey: "inputColorMatrix")
        return f
    }
}
