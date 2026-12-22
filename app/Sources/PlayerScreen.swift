// What the keyboard's screen shows while something plays. The seconds and the progress bar move, and a title that is too long scrolls.
// Every change makes the key lights blink faintly, so the title rests between two passes, and one step changes only its own strip.
import AppKit

func clock(_ s: Double) -> String { let t = Int(s); return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60) }

final class PlayerScreen {
    static let hold = 10.0                                     // seconds a stopped song stays, so short pauses and the gap between two songs do not end live drawing
    static let artWait = 1.5                                   // a new song's cover follows a moment later: wait for it and draw once
    /// A long title waits (starting live drawing takes 3 of these seconds), passes once, then rests before the next pass. Speed in pixels a second:
    /// 5 to 6 a step, as the keyboard takes 5 to 6 steps a second.
    static let wait = 5.0, rest = 8.0, speed = 30.0, gap = 30.0
    private var title: (text: String, line: CTLine?, width: Double, since: Double) = ("", nil, 0, 0)
    private var key = "", picture: Picture?, shown: Track?, lastPlaying = -Double.infinity, new: Track?, newSince = 0.0, icons = [String: CGImage](), back: (CGImage, CGImage)?

    /// The picture for this moment, or nil when the keyboard should show its own. Only what was seen playing is ever shown.
    func picture(_ t: Track?, now: Double) -> Picture? {
        let recent = now - lastPlaying <= Self.hold
        if let t, t.active(now) {
            if t.art == nil, shown.map({ !$0.same(t) }) ?? true {
                if new.map({ !$0.same(t) }) ?? true { new = t; newSince = now }
                if now - newSince < Self.artWait { return recent ? picture : nil }
            }
            shown = t; new = nil; lastPlaying = now; return render(t, now, stopped: false)
        }
        new = nil
        guard recent, let s = shown else { shown = nil; picture = nil; key = ""; return nil }
        if let t, t.same(s) { shown = t; return render(t, now, stopped: true) }
        return picture
    }
    private func render(_ t: Track, _ now: Double, stopped: Bool) -> Picture {
        let p = t.position(now), time = t.duration > 0 ? "\(clock(p)) - \(clock(t.duration))" : clock(p), bar = t.duration > 0 ? Int(p / t.duration * 84) : -1
        if title.text != t.title || title.line == nil {
            let one = t.title.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces), l = lines(one.count > 120 ? one.prefix(120) + "…" : one, .boldSystemFont(ofSize: 14), CGColor(gray: 1, alpha: 1), 10_000, 1).first
            title = (t.title, l, l.map { CTLineGetTypographicBounds($0, nil, nil, nil) } ?? 0, now)
        }
        if stopped { title.since = now }                       // stands still while paused
        let step = Self.scroll(title.width, now - title.since)
        let k = [t.title, t.artist, t.app, time, "\(step) \(bar) \(stopped) \(t.art.map { ObjectIdentifier($0).hashValue } ?? 0)"].joined(separator: "\n")
        if k != key || picture == nil { key = k; picture = draw(t, time, bar, stopped, step) }
        return picture!
    }
    /// How far a title of this width has moved to the left after `t` seconds. One that fits stays where it is.
    static func scroll(_ width: Double, _ t: Double) -> Int {
        guard width > 90, t > wait else { return 0 }
        let way = (width + gap).rounded(), d = (t - wait).truncatingRemainder(dividingBy: way / speed + rest) * speed; return d < way ? Int(d) : 0
    }
    /// The title in a strip of its own, which is small enough for one page. While it scrolls, it fades at the edges and its start follows its end.
    private func drawTitle(_ c: CGContext, _ step: Int) {
        guard let l = title.line else { return }
        let strip = CGRect(x: 0, y: 93, width: 96, height: 20), y: CGFloat = 107; c.saveGState(); c.clip(to: strip); defer { c.restoreGState() }
        if title.width <= 90 { put(c, l, 48, y, 0.5); return }
        c.beginTransparencyLayer(auxiliaryInfo: nil); let x = 4 - CGFloat(step); put(c, l, x, y, 0); put(c, l, x + CGFloat((title.width + Self.gap).rounded()), y, 0)
        c.setBlendMode(.destinationIn); let clear = CGColor(gray: 0, alpha: 0), full = CGColor(gray: 0, alpha: 1), left = CGFloat(min(step, 8)) / 96
        c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [left > 0 ? clear : full, full, full, clear] as CFArray, locations: [0, left, 86 / 96, 1])!, start: .zero, end: CGPoint(x: 96, y: 0), options: [])
        c.endTransparencyLayer()
    }

    private func draw(_ t: Track, _ time: String, _ bar: Int, _ stopped: Bool, _ step: Int) -> Picture { paint(dither: true) { c in
        c.setFillColor(.black); c.fill(CGRect(x: 0, y: 0, width: 96, height: 160)); if let b = (t.art ?? icon(t.app)).flatMap(backdrop) { image(c, b, CGRect(x: 0, y: 0, width: 96, height: 160)) }
        if let a = t.art {                                     // fills the square; wide video pictures lose their sides, as in Control Center
            let r = CGRect(x: 10, y: 10, width: 76, height: 76), k = max(76 / CGFloat(a.width), 76 / CGFloat(a.height)); c.saveGState()
            c.addPath(CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil)); c.clip(); image(c, a, CGRect(x: r.midX - CGFloat(a.width) * k / 2, y: r.midY - CGFloat(a.height) * k / 2, width: CGFloat(a.width) * k, height: CGFloat(a.height) * k)); c.restoreGState()
        } else if let i = icon(t.app) { image(c, i, CGRect(x: 18, y: 18, width: 60, height: 60)) }
        let white = CGColor(gray: 1, alpha: 1), gray = CGColor(gray: 1, alpha: 0.75)
        drawTitle(c, step)
        for l in lines(t.artist, .systemFont(ofSize: 11), gray, 92, 1) { put(c, l, 48, 123, 0.5) }
        if bar >= 0 { c.setFillColor(CGColor(gray: 1, alpha: 0.28)); c.fill(CGRect(x: 6, y: 131, width: 84, height: 4)); c.setFillColor(white); c.fill(CGRect(x: 6, y: 131, width: bar, height: 4)) }
        if stopped { c.setFillColor(gray); c.fill(CGRect(x: 6, y: 143, width: 2, height: 8)); c.fill(CGRect(x: 10, y: 143, width: 2, height: 8)) }
        let room: CGFloat = stopped ? 76 : 90          // beside the pause sign there is less room
        for l in lines(time, fit(time, room, 12) { .monospacedDigitSystemFont(ofSize: $0, weight: .medium) }, white, room + 4, 1) { put(c, l, stopped ? 54 : 48, 151, 0.5) }
    } }
    private func backdrop(_ art: CGImage) -> CGImage? { if let b = back, b.0 === art { return b.1 }; guard let b = soften(art) else { return nil }; back = (art, b); return b }

    private func icon(_ app: String) -> CGImage? {
        if let i = icons[app] { return i }
        guard !app.isEmpty, let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app) else { return nil }
        var r = CGRect(x: 0, y: 0, width: 128, height: 128); icons[app] = NSWorkspace.shared.icon(forFile: u.path).cgImage(forProposedRect: &r, context: nil, hints: nil); return icons[app]
    }
}
