// Renders the application icon into an .iconset folder: swift make_icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px) / 1024
    let bg = NSBezierPath(roundedRect: NSRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(calibratedRed: 0.16, green: 0.36, blue: 0.75, alpha: 1), ending: NSColor(calibratedRed: 0.07, green: 0.16, blue: 0.40, alpha: 1))!
        .draw(in: bg, angle: -90)
    // window shape
    let win = NSRect(x: 230 * s, y: 300 * s, width: 564 * s, height: 420 * s)
    NSColor(calibratedWhite: 0.97, alpha: 1).setFill()
    NSBezierPath(roundedRect: win, xRadius: 28 * s, yRadius: 28 * s).fill()
    NSColor(calibratedRed: 0.85, green: 0.89, blue: 0.95, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: win.minX, y: win.maxY - 80 * s, width: win.width, height: 80 * s), xRadius: 28 * s, yRadius: 28 * s).fill()
    NSRect(x: win.minX, y: win.maxY - 80 * s, width: win.width, height: 30 * s).fill()
    for (i, c) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
        c.setFill(); NSBezierPath(ovalIn: NSRect(x: win.minX + (30 + CGFloat(i) * 50) * s, y: win.maxY - 55 * s, width: 30 * s, height: 30 * s)).fill()
    }
    NSColor(calibratedRed: 0.55, green: 0.62, blue: 0.75, alpha: 1).setFill()
    for i in 0..<4 { NSRect(x: win.minX + 50 * s, y: win.maxY - (130 + CGFloat(i) * 55) * s, width: (i % 2 == 0 ? 300 : 220) * s, height: 22 * s).fill() }
    // wrench-ish hack mark: a bold hex braces glyph
    let txt = NSAttributedString(string: "{ }", attributes: [.font: NSFont.systemFont(ofSize: 260 * s, weight: .black),
                                                            .foregroundColor: NSColor(calibratedRed: 0.98, green: 0.62, blue: 0.12, alpha: 1)])
    let sz = txt.size()
    txt.draw(at: NSPoint(x: 600 * s - sz.width / 2, y: 170 * s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128), ("128x128@2x", 256),
                   ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: out.appendingPathComponent("icon_\(name).png"))
}
