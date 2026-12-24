// Usage: swift make-icon.swift <output.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), g = NSGraphicsContext.current!.cgContext
    let tile = NSBezierPath(roundedRect: NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8),
                            xRadius: s * 0.18, yRadius: s * 0.18)
    NSGradient(starting: NSColor(red: 0.05, green: 0.03, blue: 0.03, alpha: 1),
               ending: NSColor(red: 0.15, green: 0.10, blue: 0.09, alpha: 1))!.draw(in: tile, angle: 90)
    tile.addClip()

    // A glowing core, and a ring that runs from daylight at the top to ember at the bottom.
    let mid = CGPoint(x: s / 2, y: s / 2), space = CGColorSpaceCreateDeviceRGB()
    func glow(_ alpha: CGFloat) -> CGColor { CGColor(red: 1, green: 0.22, blue: 0, alpha: alpha) }
    g.drawRadialGradient(CGGradient(colorsSpace: space, colors: [glow(0.55), glow(0)] as CFArray, locations: nil)!,
                         startCenter: mid, startRadius: 0, endCenter: mid, endRadius: s * 0.36, options: [])
    NSGradient(starting: NSColor(red: 0.9, green: 0.05, blue: 0, alpha: 1),
               ending: NSColor(red: 1, green: 0.5, blue: 0.1, alpha: 1))!
        .draw(in: NSBezierPath(ovalIn: NSRect(x: s * 0.4, y: s * 0.4, width: s * 0.2, height: s * 0.2)), angle: 90)
    g.saveGState()
    g.addArc(center: mid, radius: s * 0.255, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    g.setLineWidth(s * 0.055)
    g.replacePathWithStrokedPath()
    g.clip()
    let sky = [CGColor(red: 1, green: 0.95, blue: 0.86, alpha: 1), CGColor(red: 1, green: 0.62, blue: 0.2, alpha: 1),
               CGColor(red: 0.92, green: 0.06, blue: 0, alpha: 1)]
    g.drawLinearGradient(CGGradient(colorsSpace: space, colors: sky as CFArray, locations: [0.1, 0.5, 0.85])!,
                         start: CGPoint(x: 0, y: s * 0.79), end: CGPoint(x: 0, y: s * 0.21), options: [])
    g.restoreGState()
    NSGraphicsContext.current?.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}
for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
