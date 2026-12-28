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

    /// Whether this macOS can recolor through a table.
    static let hasTables: Bool = {
        guard let c = filterClass, c.responds(to: NSSelectorFromString("filterTypes")) else { return false }
        return (c.perform(NSSelectorFromString("filterTypes"))?.takeUnretainedValue() as? [String])?.contains("lut") == true
    }()

    /// The window server reads the table from a tall image: red runs across, green down, and there
    /// is one block of rows per step of blue. Its colors get converted to the display's color space,
    /// so `filter` must be given that same space to keep them as they are.
    static func pixels(table: [RGB]) -> Data {
        var pixels: [UInt16] = []
        pixels.reserveCapacity(table.count * 4)
        for c in table {
            pixels.append(UInt16(c.r * 65535 + 0.5))
            pixels.append(UInt16(c.g * 65535 + 0.5))
            pixels.append(UInt16(c.b * 65535 + 0.5))
            pixels.append(.max)
        }
        return pixels.withUnsafeBytes { Data($0) }
    }

    static func filter(pixels: Data, space: CGColorSpace) -> NSObject? {
        let n = Pipeline.tableSize
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue
        guard let provider = CGDataProvider(data: pixels as CFData), let f = make("lut"),
              let image = CGImage(width: n, height: n * n, bitsPerComponent: 16, bitsPerPixel: 64, bytesPerRow: n * 8,
                                  space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return nil }
        f.setValue(image, forKey: "inputColorMap")
        return f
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
