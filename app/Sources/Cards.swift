// The event, rain and focus timer screens. They change at most once a minute.
import AppKit

private let white = CGColor(gray: 1, alpha: 1)
private func text(_ c: CGContext, _ s: String, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .bold, alpha: CGFloat = 1) {
    for l in lines(s, fit(s, 88, size) { round($0, weight) }, CGColor(gray: 1, alpha: alpha), 92, 1) { put(c, l, 48, y, 0.5) } }

final class EventScreen {
    private let cache = Cache()
    func picture(_ e: Event, now: Double) -> Picture {
        let m = e.minutes(now), day = dayNumber(e.start), at = timeText(e.start)
        return cache.get("\(e.id)\n\(e.title)\n\(e.color) \(m) \(day) \(at)") { paint(dither: true) { c in
            gradient(c, [mix(e.color, 0x000000, 0.25), mix(e.color, 0x0A0A18, 0.72)])
            c.saveGState(); shadow(c, 2, 5, 0.4); c.beginTransparencyLayer(auxiliaryInfo: nil)      // a calendar page with the day
            let page = CGPath(roundedRect: CGRect(x: 26, y: 12, width: 44, height: 44), cornerWidth: 9, cornerHeight: 9, transform: nil); c.addPath(page); c.clip()
            c.setFillColor(white); c.fill(CGRect(x: 26, y: 12, width: 44, height: 44)); c.setFillColor(rgb(0xF04438)); c.fill(CGRect(x: 26, y: 12, width: 44, height: 13)); c.endTransparencyLayer(); c.restoreGState()
            for l in lines(day, round(24, .bold), rgb(0x1F2430), 44, 1) { put(c, l, 48, 49, 0.5) }
            shadow(c); let title = lines(e.title, round(13, .bold), white, 90, 3)
            for (i, l) in title.enumerated() { put(c, l, 48, [90, 82, 75][title.count - 1] + 15 * CGFloat(i), 0.5) }
            text(c, m == 0 ? "now" : "in \(m) min", 130, 18); text(c, at, 147, 11, .semibold, alpha: 0.8)
        } }
    }
}

final class RainCard {
    private let cache = Cache(), art: WeatherScreen
    init(_ w: WeatherScreen) { art = w }
    func picture(_ w: Weather, now: Double) -> Picture? {
        guard let soon = w.wet(now) else { return nil }
        return cache.get("\(soon) \(w.day) \(w.city)") { paint(dither: true) { c in
            let sky: Sky = w.snow ? .snow : .rain; sky.draw(c, day: w.day); art.icons(c, sky, w.day); shadow(c)
            text(c, w.snow ? "Snow" : "Rain", 100, 20); text(c, soon, 119, 14, .semibold); text(c, w.city, 149, 12.5)
        } }
    }
}

final class FocusScreen {
    private let cache = Cache()
    /// For the first moments after the break, `over` shows that it has ended.
    func picture(_ f: Focus, now: Double) -> Picture {
        let phase = f.phase(now), left = Int(((f.end(now) - now) / 60).rounded(.up)), whole = (phase == .work ? f.work : f.rest) / 60, until = timeText(f.end(now))
        return cache.get("\(phase) \(phase == .over ? 0 : left) \(until) \(f.work) \(f.rest)") { paint(dither: true) { c in
            let rest = phase == .rest, ring = rest ? rgb(0x9CF5C4) : rgb(0xFFB26B); gradient(c, rest ? [0x0B4A4F, 0x1E8C6E] : [0x2A1A5E, 0x8A2F6B])
            func arc(_ part: Double, _ color: CGColor) { c.setStrokeColor(color); c.setLineWidth(8); c.setLineCap(.round); c.addArc(center: CGPoint(x: 48, y: 54), radius: 36, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * CGFloat(min(part, 0.9999)), clockwise: false); c.strokePath() }
            arc(1, CGColor(gray: 1, alpha: 0.18)); shadow(c)
            if phase == .over {
                arc(1, ring); c.setStrokeColor(white); c.setLineWidth(7); c.setLineJoin(.round); c.move(to: CGPoint(x: 34, y: 55)); c.addLine(to: CGPoint(x: 44, y: 65)); c.addLine(to: CGPoint(x: 63, y: 44)); c.strokePath()
                text(c, f.rest > 0 ? "Break is over" : "Time is up", 122, 14); text(c, f.rest > 0 ? "Ready to go?" : "Well done!", 140, 11, .semibold, alpha: 0.8); return
            }
            arc(Double(left) / max(1, whole.rounded(.up)), ring)
            for l in lines("\(left)", fit("\(left)", 54, 32) { round($0, .bold) }, white, 60, 1) { put(c, l, 48, 62, 0.5) }; text(c, "min", 76, 11, .semibold, alpha: 0.8)
            text(c, rest ? "Break" : "Focus", 124, 18); text(c, "until \(until)", 142, 11, .semibold, alpha: 0.8)
        } }
    }
}
