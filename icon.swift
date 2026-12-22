// Draws the app icon: `swift icon.swift <folder>` writes icon_<size>.png for macOS and Windows.
import Cocoa
let out = CommandLine.arguments[1]
for px in [16, 32, 48, 64, 128, 256, 512, 1024] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext; c.scaleBy(x: Double(px) / 1024, y: Double(px) / 1024)
    func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ fill: NSColor) { fill.setFill(); NSBezierPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r).fill() }
    let back = NSBezierPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(red: 0.20, green: 0.47, blue: 0.96, alpha: 1), ending: NSColor(red: 0.10, green: 0.27, blue: 0.72, alpha: 1))!.draw(in: back, angle: -90)
    box(190, 400, 380, 270, 28, .white); box(345, 330, 70, 80, 0, .white); box(290, 310, 180, 34, 17, .white)          // display
    box(600, 330, 240, 340, 32, .white); box(624, 354, 192, 292, 14, NSColor(red: 0.13, green: 0.34, blue: 0.82, alpha: 1))   // tablet
    let p = NSBezierPath(); for (i, q) in [(500, 600), (500, 400), (548, 446), (580, 372), (618, 388), (586, 460), (650, 462)].enumerated() { let q = CGPoint(x: q.0, y: q.1); i == 0 ? p.move(to: q) : p.line(to: q) }; p.close()
    p.lineWidth = 30; p.lineJoinStyle = .round; NSColor(red: 0.10, green: 0.27, blue: 0.72, alpha: 1).setStroke(); p.stroke(); NSColor(red: 1, green: 0.62, blue: 0.16, alpha: 1).setFill(); p.fill()     // pointer crossing over
    NSGraphicsContext.current!.flushGraphics()
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(out)/icon_\(px).png"))
}
