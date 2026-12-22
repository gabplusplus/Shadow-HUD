// The symbols for the menu bar. Each has a filled form for while the app draws on the keyboard, and an outlined one.
import AppKit

enum MenuSymbol: Int, CaseIterable {
    case keyboard, screen, keycap, keys, music, glow
    var name: String { ["Keyboard with screen", "Mini screen", "Keycap", "Screen above keys", "Keycap with music", "Glowing screen"][rawValue] }
    private var width: CGFloat { [23, 14, 18, 18, 18, 20][rawValue] }

    func image(on: Bool) -> NSImage {
        let i = NSImage(size: NSSize(width: width, height: 18), flipped: true) { _ in self.draw(NSGraphicsContext.current!.cgContext, on); return true }
        i.isTemplate = true; i.accessibilityDescription = "Keyboard HUD"; return i
    }
    private func draw(_ c: CGContext, _ on: Bool) {
        func path(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath { let r = min(r, w / 2, h / 2); return CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil) }
        func fill(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) { c.addPath(path(x, y, w, h, r)); c.fillPath() }
        func frame(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ line: CGFloat = 1.4) { c.setLineWidth(line); c.addPath(path(x + line / 2, y + line / 2, w - line, h - line, r - line / 2)); c.strokePath() }
        func hole(_ f: () -> Void) { c.saveGState(); c.setBlendMode(.clear); f(); c.restoreGState() }
        switch self {
        case .keyboard:
            frame(0.5, 2.5, 22, 13, 3.5); for x in [3.5, 6.7, 9.9] as [CGFloat] { fill(x, 5.6, 2, 2, 0.6) }; fill(3.5, 10.2, 8.4, 2, 0.8)
            if on { fill(14.6, 5.2, 5, 7.6, 1.2) } else { frame(14.6, 5.2, 5, 7.6, 1.2, 1.2) }
        case .screen:
            if on { fill(1, 0.5, 12, 17, 3); hole { fill(3.5, 3, 7, 7, 1.4); fill(3.5, 12.4, 7, 1.6, 0.8) } } else { frame(1, 0.5, 12, 17, 3); fill(3.8, 3.4, 6.4, 6.4, 1.2); fill(3.8, 12.3, 6.4, 1.5, 0.7) }
        case .keycap:
            if on { fill(0.8, 0.8, 16.4, 16.4, 4); hole { frame(3.6, 2.6, 10.8, 10, 2.4, 1.3) } } else { frame(0.8, 0.8, 16.4, 16.4, 4); frame(3.8, 2.8, 10.4, 9.6, 2.2, 1.2) }
        case .keys:
            for x in [0.6, 6.7, 12.8] as [CGFloat] { fill(x, 12.8, 4.6, 4.2, 1.2) }
            if on { fill(3, 0.6, 12, 10.4, 2.6); hole { fill(5.4, 7.2, 7.2, 1.4, 0.7) } } else { frame(3, 0.6, 12, 10.4, 2.6); fill(5.6, 7, 6.8, 1.3, 0.6) }
        case .music:
            func note() {
                fill(5.2, 10.4, 3.6, 2.9, 1.5); fill(10.2, 9.4, 3.6, 2.9, 1.5); fill(7.6, 4.6, 1.2, 7.2, 0.4); fill(12.6, 3.8, 1.2, 7, 0.4)
                c.addLines(between: [CGPoint(x: 7.6, y: 4.6), CGPoint(x: 13.8, y: 3.6), CGPoint(x: 13.8, y: 6), CGPoint(x: 7.6, y: 7)]); c.fillPath()
            }
            if on { fill(0.8, 0.8, 16.4, 16.4, 4.2); hole(note) } else { frame(0.8, 0.8, 16.4, 16.4, 4.2); note() }
        case .glow:
            if on { fill(5, 2.4, 10, 13.2, 2.6) } else { frame(5, 2.4, 10, 13.2, 2.6) }; c.setLineWidth(1.4); c.setLineCap(.round)
            for (y, dx, dy) in [(9, 1.6, 0), (4.4, 1.3, -1.1), (13.6, 1.3, 1.1)] as [(CGFloat, CGFloat, CGFloat)] { for s in [-1, 1] as [CGFloat] { c.move(to: CGPoint(x: 10 + s * 7.3, y: y)); c.addLine(to: CGPoint(x: 10 + s * (7.3 + dx), y: y + dy)) } }; c.strokePath()
        }
    }
}
