import AppKit

/// Original DockKeys mark: a command key connected to a three-app Dock.
enum DockKeysBrand {
    static func draw(in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scaleX(by: rect.width / 256, yBy: rect.height / 256)
        transform.concat()
        let tile = NSBezierPath(roundedRect: NSRect(x: 8, y: 8, width: 240, height: 240), xRadius: 54, yRadius: 54)
        NSGradient(starting: NSColor(srgbRed: 0.14, green: 0.69, blue: 1, alpha: 1), ending: NSColor(srgbRed: 0.12, green: 0.28, blue: 0.88, alpha: 1))!.draw(in: tile, angle: -75)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow(); shadow.shadowColor = NSColor.black.withAlphaComponent(0.17)
        shadow.shadowBlurRadius = 10; shadow.shadowOffset = NSSize(width: 0, height: -6); shadow.set()
        NSColor.white.withAlphaComponent(0.95).setFill()
        NSBezierPath(roundedRect: NSRect(x: 57, y: 98, width: 142, height: 111), xRadius: 25, yRadius: 25).fill()
        NSGraphicsContext.restoreGraphicsState()
        let glyph: NSString = "⌘"
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 77, weight: .regular), .foregroundColor: NSColor(srgbRed: 0.10, green: 0.40, blue: 0.91, alpha: 1)]
        let size = glyph.size(withAttributes: attributes)
        glyph.draw(at: NSPoint(x: 128 - size.width / 2, y: 112), withAttributes: attributes)
        NSColor.white.withAlphaComponent(0.30).setFill()
        NSBezierPath(roundedRect: NSRect(x: 34, y: 37, width: 188, height: 47), xRadius: 16, yRadius: 16).fill()
        for (index, x) in [66, 113, 160].enumerated() {
            NSColor.white.withAlphaComponent(index == 1 ? 1 : 0.70).setFill()
            NSBezierPath(roundedRect: NSRect(x: CGFloat(x), y: index == 1 ? 49 : 47, width: 29, height: 29), xRadius: 8, yRadius: 8).fill()
        }
        let link = NSBezierPath(); link.move(to: NSPoint(x: 128, y: 98)); link.line(to: NSPoint(x: 128, y: 84))
        link.lineWidth = 5; link.lineCapStyle = .round; NSColor.white.withAlphaComponent(0.8).setStroke(); link.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
    static func image(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { bounds in draw(in: bounds); return true }
    }
}
