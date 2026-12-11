import AppKit

/// A bucket with a record peeking out, as a template image so it follows the menu bar's colour.
/// A dot in the corner means an update is waiting.
func menuBarIcon(updateWaiting: Bool = false) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
        NSColor.black.set()
        // Record: the top half of a disc with a hole in it.
        let record = NSBezierPath()
        record.appendArc(withCenter: NSPoint(x: 9, y: 10), radius: 6.5, startAngle: 0, endAngle: 180)
        record.close()
        record.appendOval(in: NSRect(x: 7.4, y: 11.4, width: 3.2, height: 3.2))
        record.windingRule = .evenOdd
        record.fill()
        // Rim and body.
        NSBezierPath(roundedRect: NSRect(x: 1, y: 8, width: 16, height: 1.8), xRadius: 0.9, yRadius: 0.9).fill()
        let body = NSBezierPath()
        body.move(to: NSPoint(x: 2.6, y: 7))
        body.line(to: NSPoint(x: 15.4, y: 7))
        body.line(to: NSPoint(x: 13.9, y: 2.2))
        body.curve(to: NSPoint(x: 12.4, y: 1), controlPoint1: NSPoint(x: 13.6, y: 1.4), controlPoint2: NSPoint(x: 13.1, y: 1))
        body.line(to: NSPoint(x: 5.6, y: 1))
        body.curve(to: NSPoint(x: 4.1, y: 2.2), controlPoint1: NSPoint(x: 4.9, y: 1), controlPoint2: NSPoint(x: 4.4, y: 1.4))
        body.close()
        body.fill()
        if updateWaiting {
            // Clear a gap around the dot so it reads as separate from the record.
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: 10.5, y: 10.5, width: 8.5, height: 8.5)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSBezierPath(ovalIn: NSRect(x: 12, y: 12, width: 5.5, height: 5.5)).fill()
        }
        return true
    }
    image.isTemplate = true
    image.accessibilityDescription = updateWaiting ? "Song Bucket, update available" : "Song Bucket"
    return image
}
