import AppKit

// Zeichnet das Notch-App-Icon und schreibt ein .iconset
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.1
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let bg = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGradient(colors: [NSColor(calibratedRed: 0.36, green: 0.42, blue: 0.95, alpha: 1),
                        NSColor(calibratedRed: 0.62, green: 0.32, blue: 0.86, alpha: 1)])!
        .draw(in: bg, angle: -60)

    bg.addClip()
    // Notch mit Live-Aktivität
    let w = rect.width * 0.72, h = rect.width * 0.2
    let r = NSRect(x: rect.midX - w / 2, y: rect.maxY - h, width: w, height: h + rect.width * 0.1)
    NSColor.black.setFill()
    NSBezierPath(roundedRect: r, xRadius: h * 0.55, yRadius: h * 0.55).fill()

    // Cover links
    let a = h * 0.56
    let art = NSRect(x: r.minX + h * 0.32, y: rect.maxY - h / 2 - a / 2, width: a, height: a)
    NSGradient(starting: NSColor.systemOrange, ending: NSColor.systemPink)!
        .draw(in: NSBezierPath(roundedRect: art, xRadius: a * 0.25, yRadius: a * 0.25), angle: -45)

    // Pegelbalken rechts
    let bw = h * 0.1
    let heights: [CGFloat] = [0.35, 0.62, 0.45, 0.55]
    for (i, f) in heights.enumerated() {
        let bh = h * f
        let x = r.maxX - h * 0.32 - CGFloat(4 - i) * bw * 1.8
        let bar = NSRect(x: x, y: rect.maxY - h / 2 - bh / 2, width: bw, height: bh)
        NSColor.systemOrange.setFill()
        NSBezierPath(roundedRect: bar, xRadius: bw / 2, yRadius: bw / 2).fill()
    }

    // Angedeutetes geöffnetes Fenster
    let pw = rect.width * 0.62, ph = rect.width * 0.3
    let panel = NSRect(x: rect.midX - pw / 2, y: rect.minY + rect.height * 0.2, width: pw, height: ph)
    NSColor(white: 0, alpha: 0.85).setFill()
    NSBezierPath(roundedRect: panel, xRadius: ph * 0.28, yRadius: ph * 0.28).fill()
    NSColor(white: 1, alpha: 0.9).setFill()
    let tri = NSBezierPath()
    let c = NSPoint(x: panel.midX, y: panel.midY)
    let t = ph * 0.22
    tri.move(to: NSPoint(x: c.x - t * 0.6, y: c.y + t))
    tri.line(to: NSPoint(x: c.x - t * 0.6, y: c.y - t))
    tri.line(to: NSPoint(x: c.x + t, y: c.y))
    tri.close()
    tri.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                   ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
    try! render(px).write(to: URL(fileURLWithPath: "\(out)/icon_\(name).png"))
}
