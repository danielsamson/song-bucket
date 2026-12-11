// Draws the app icon. Run with: swift icon.swift <output.png>
import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}
func shadowed(_ blur: CGFloat, _ y: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowBlurRadius = blur
    s.shadowOffset = NSSize(width: 0, height: y)
    s.shadowColor = color(0x1A0533, alpha)
    s.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

// Background tile on the standard macOS icon grid.
let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
shadowed(36, -16, 0.35) { color(0x4A1D96).setFill(); tile.fill() }
tile.addClip()
NSGradient(colors: [color(0x2B1672), color(0x8B2FC9), color(0xF0507A), color(0xFFA45B)],
           atLocations: [0, 0.4, 0.75, 1], colorSpace: .sRGB)!.draw(in: tile.bounds, angle: -68)
NSGradient(starting: color(0xFFFFFF, 0.28), ending: color(0xFFFFFF, 0))!
    .draw(fromCenter: NSPoint(x: 330, y: 850), radius: 0, toCenter: NSPoint(x: 330, y: 850), radius: 520, options: [])

/// A vinyl record with a coloured label.
func record(_ c: NSPoint, _ r: CGFloat, _ label: Int, _ alpha: CGFloat) {
    func disc(_ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
    }
    shadowed(30, -14, 0.4 * alpha) { color(0x170A2E, alpha).setFill(); disc(r).fill() }
    color(0xFFFFFF, 0.13 * alpha).setStroke()
    for f in [0.86, 0.72, 0.58] { let p = disc(r * f); p.lineWidth = r * 0.018; p.stroke() }
    color(label, alpha).setFill(); disc(r * 0.42).fill()
    color(0x170A2E, alpha).setFill(); disc(r * 0.08).fill()
}

// Songs dropping in; the highest one is already fading away.
record(NSPoint(x: 700, y: 790), 70, 0x7CF5D4, 0.45)
record(NSPoint(x: 385, y: 605), 150, 0xFFD166, 1)
record(NSPoint(x: 610, y: 575), 185, 0x5EE7FF, 1)

// Handle behind the bucket.
let handle = NSBezierPath()
handle.move(to: NSPoint(x: 240, y: 548))
handle.curve(to: NSPoint(x: 784, y: 548), controlPoint1: NSPoint(x: 150, y: 250), controlPoint2: NSPoint(x: 874, y: 250))

// Frosted glass bucket in front of the records.
let body = NSBezierPath()
body.move(to: NSPoint(x: 240, y: 548))
body.curve(to: NSPoint(x: 784, y: 548), controlPoint1: NSPoint(x: 340, y: 490), controlPoint2: NSPoint(x: 684, y: 490))
body.line(to: NSPoint(x: 718, y: 252))
body.curve(to: NSPoint(x: 306, y: 252), controlPoint1: NSPoint(x: 680, y: 176), controlPoint2: NSPoint(x: 344, y: 176))
body.close()
shadowed(50, -22, 0.45) { color(0xFFFFFF, 0.34).setFill(); body.fill() }
NSGradient(starting: color(0xFFFFFF, 0.5), ending: color(0xFFFFFF, 0.12))!.draw(in: body, angle: -75)
color(0xFFFFFF, 0.65).setStroke(); body.lineWidth = 7; body.stroke()

let rim = NSBezierPath()
rim.move(to: NSPoint(x: 240, y: 548))
rim.curve(to: NSPoint(x: 784, y: 548), controlPoint1: NSPoint(x: 340, y: 490), controlPoint2: NSPoint(x: 684, y: 490))
color(0xFFFFFF, 0.95).setStroke(); rim.lineWidth = 24; rim.lineCapStyle = .round; rim.stroke()

shadowed(14, -6, 0.3) {
    color(0xFFFFFF, 0.9).setStroke(); handle.lineWidth = 20; handle.lineCapStyle = .round; handle.stroke()
}
color(0xFFFFFF).setFill()
for x in [240.0, 784.0] { NSBezierPath(ovalIn: NSRect(x: x - 26, y: 522, width: 52, height: 52)).fill() }

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
