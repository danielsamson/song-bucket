// Draws the installer window's background. Run with: swift dmg-background.swift <scale> <output.png>
import AppKit

let scale = Int(CommandLine.arguments[1])!
let size = NSSize(width: 640, height: 420)
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = size
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func color(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}
/// Positions are measured from the top, the way Finder places icons.
func text(_ s: String, _ top: CGFloat, _ font: NSFont, _ c: NSColor) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let a: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: c, .paragraphStyle: style]
    let h = (s as NSString).size(withAttributes: a).height
    (s as NSString).draw(in: NSRect(x: 0, y: size.height - top - h, width: size.width, height: h), withAttributes: a)
}
func rounded(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    return base.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? base
}

// Light, so Finder's dark icon names stay readable.
NSGradient(colors: [color(0xF3EEFF), color(0xFFEFF3), color(0xFFF4E8)])!.draw(in: NSRect(origin: .zero, size: size), angle: -55)

text("Drag Song Bucket into Applications", 40, rounded(24, .bold), color(0x2B1672))
text("Then open it from there. It lives in your menu bar.", 76, rounded(13, .medium), color(0x6B5A8E))

// Arrow from the app (x 170) to Applications (x 470).
let y = size.height - 205
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 258, y: y))
arrow.curve(to: NSPoint(x: 378, y: y), controlPoint1: NSPoint(x: 295, y: y + 28), controlPoint2: NSPoint(x: 342, y: y + 28))
arrow.lineWidth = 7
arrow.lineCapStyle = .round
color(0x8B2FC9).setStroke()
arrow.stroke()
let head = NSBezierPath()
head.move(to: NSPoint(x: 361, y: y + 25))
head.line(to: NSPoint(x: 381, y: y - 2))
head.line(to: NSPoint(x: 348, y: y - 4))
head.lineWidth = 7
head.lineCapStyle = .round
head.lineJoinStyle = .round
head.stroke()

let card = NSBezierPath(roundedRect: NSRect(x: 60, y: 28, width: 520, height: 80), xRadius: 16, yRadius: 16)
color(0xFFFFFF, 0.75).setFill()
card.fill()
text("First time only: macOS will say it can't verify the app. Click Done, then", 326, rounded(12, .medium), color(0x3D2E63))
text("System Settings  >  Privacy & Security  >  Open Anyway", 348, rounded(13, .bold), color(0x2B1672))
text("This is because the app isn't registered with Apple.", 370, rounded(11, .regular), color(0x7A6B9A))

try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
