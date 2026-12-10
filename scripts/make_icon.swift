// Renders Resources/AppIcon.icns: a white aperture on a warm near-black rounded square.
import AppKit
let sizes = [16, 32, 64, 128, 256, 512, 1024]
let set = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px), inset = s * 0.1, rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(starting: NSColor(red: 0.20, green: 0.19, blue: 0.18, alpha: 1), ending: NSColor(red: 0.09, green: 0.09, blue: 0.085, alpha: 1))!.draw(in: bg, angle: -90)
    let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.42, weight: .light).applying(.init(paletteColors: [NSColor(red: 0.925, green: 0.914, blue: 0.886, alpha: 1)]))
    if let sym = NSImage(systemSymbolName: "camera.aperture", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let r = NSRect(x: (s - sym.size.width) / 2, y: (s - sym.size.height) / 2, width: sym.size.width, height: sym.size.height)
        sym.draw(in: r)
    }
    let dot = s * 0.07
    NSColor(red: 0.851, green: 0.467, blue: 0.341, alpha: 1).setFill()
    NSBezierPath(ovalIn: NSRect(x: rect.maxX - dot * 2.2, y: rect.maxY - dot * 2.2, width: dot, height: dot)).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for px in sizes {
    if px <= 512 { try! render(px).write(to: set.appendingPathComponent("icon_\(px)x\(px).png")) }
    if px >= 32 { try! render(px).write(to: set.appendingPathComponent("icon_\(px/2)x\(px/2)@2x.png")) }
}
