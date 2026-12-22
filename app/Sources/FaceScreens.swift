// Draws the default faces: a clock, and own photos and GIFs with complications. The weather face is in WeatherScreen.swift.
import AppKit

final class ClockScreen {
    private let cache = Cache()
    func picture(now: Double) -> Picture {
        let time = timeText(now), date = dateText(now); return cache.get(time + date) { paint(dither: true) { c in
            gradient(c, [0x10142E, 0x2B2466, 0x7A3B86]); let white = CGColor(gray: 1, alpha: 1), parts = time.split { !$0.isNumber }.map(String.init); shadow(c, 1, 4, 0.45)
            if parts.count == 2 { for (s, y, color) in [(parts[0], 62, white), (parts[1], 113, rgb(0xFFB08A))] as [(String, CGFloat, CGColor)] { for l in lines(s, round(58, .bold), color, 96, 1) { put(c, l, 48, y, 0.5) } } }
            else { for l in lines(time, fit(time, 86, 34) { round($0, .bold) }, white, 94, 1) { put(c, l, 48, 88, 0.5) } }
            for l in lines(date, fit(date, 86, 13) { round($0, .semibold) }, CGColor(gray: 1, alpha: 0.85), 94, 1) { put(c, l, 48, 143, 0.5) }
        } }
    }
}

/// One photo or GIF.
final class CustomScreen {
    enum Result { case picture(Picture), loading, missing }
    private var key = "", look = "", last: Picture?, place = 0.0, at = 0.0, next = 0.0      // where in the GIF, when that was drawn, and when to move on
    /// `still` shows only the first frame of a GIF.
    func picture(_ f: CustomFace, _ sky: Weather?, now: Double, still: Bool = false) -> Result {
        let art: FaceArt.Art; switch FaceArt.shared.get(f.file) { case .loading: return last.map { .picture($0) } ?? .loading; case .failed: return .missing; case .ready(let a): art = a }
        let moves = art.frames.count > 1 && !still, spots = Self.texts(f, sky, now), face = "\(f)\(moves)", k = face + "\(spots)", same = face == look; look = face
        if k == key, let p = last, !moves || (now >= at && now < next) { return .picture(p) }
        guard moves else { key = k; let p = paint(dither: true) { c in Self.draw(c, f, art.frames[0], art.soft); Self.write(c, spots) }; last = p; return .picture(p) }
        // Short loops get slower instead of jumping about: a step is never more than a sixth of the whole.
        if last != nil { place = (place + min(max(now - at, 0), art.length / 6)).truncatingRemainder(dividingBy: art.length) }; at = now
        let frame = art.frames[min(art.frames.count - 1, Int(place / art.length * Double(art.frames.count)))]; var p = paint(detail: false) { c in Self.draw(c, f, frame, art.soft); Self.write(c, spots) }, used = 1
        if same, let old = last { p = squeeze(p, onto: old, pages: f.motion.pages); used = LiveScreen.plan(from: old, to: p).count }
        let low = p.exact; p.fine = paint { c in image(c, low, CGRect(x: 0, y: 0, width: 96, height: 160)); Self.write(c, spots) }.fine      // the preview shows the simpler colors too
        next = now + max(f.motion.every, CustomFace.page * Double(used)); key = k; last = p; return .picture(p)
    }
    private static func draw(_ c: CGContext, _ f: CustomFace, _ i: CGImage, _ soft: CGImage?) {
        let all = CGRect(x: 0, y: 0, width: 96, height: 160), w = CGFloat(i.width), h = CGFloat(i.height), k = f.fill ? max(96 / w, 160 / h) : min(96 / w, 160 / h), shift = f.fill ? min(max(f.shift, 0), 1) : 0.5
        c.setFillColor(.black); c.fill(all); if !f.fill, let s = soft { image(c, s, all) }
        image(c, i, CGRect(x: ((96 - w * k) * shift).rounded(), y: ((160 - h * k) * shift).rounded(), width: (w * k).rounded(), height: (h * k).rounded()))
    }
    /// What to write where: text and size. Several in one place are stacked.
    static func texts(_ f: CustomFace, _ sky: Weather?, _ now: Double) -> [Int: [(String, CGFloat)]] {
        var out = [Int: [(String, CGFloat)]]()
        for k in Complication.Kind.allCases { for e in f.extras where e.kind == k && 0...8 ~= e.spot {
            switch k {
            case .time: out[e.spot, default: []].append((timeText(now), e.large ? 30 : 11))
            case .date: out[e.spot, default: []].append((dateText(now), e.large ? 15 : 10))
            case .weather: if let w = sky, w.fresh(now) { out[e.spot, default: []].append((degrees(w.temperature), e.large ? 26 : 11)) }
            }
        } }
        return out
    }
    private static func write(_ c: CGContext, _ spots: [Int: [(String, CGFloat)]]) {
        func shade(_ from: CGFloat, _ to: CGFloat) { c.drawLinearGradient(CGGradient(colorsSpace: nil, colors: [CGColor(gray: 0, alpha: 0.38), CGColor(gray: 0, alpha: 0)] as CFArray, locations: nil)!, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: []) }
        if spots.keys.contains(where: { $0 < 3 }) { shade(0, 48) }; if spots.keys.contains(where: { $0 > 5 }) { shade(160, 104) }
        c.saveGState(); shadow(c, 1, 3, 0.7); defer { c.restoreGState() }
        for (spot, all) in spots {
            // Neighbors in one row get smaller together until they no longer touch.
            let row = spots.filter { $0.key / 3 == spot / 3 }; var k: CGFloat = 1
            func width(_ col: Int) -> CGFloat { (row[spot / 3 * 3 + col] ?? []).map { NSAttributedString(string: $0.0, attributes: [.font: round($0.1 * k, .bold)]).size().width }.max() ?? 0 }
            while row.count > 1, k > 0.35 { let (l, m, r) = (width(0), width(1), width(2)); if m > 0 ? max(l, r) + m / 2 <= 38 : l + r <= 80 { break }; k -= 0.05 }
            let fonts = all.map { t in fit(t.0, 88, t.1 * k) { round($0, .bold) } }, high = fonts.map(\.capHeight), gap: CGFloat = 6, whole = high.reduce(0, +) + gap * CGFloat(all.count - 1), col = CGFloat(spot % 3)
            var y = [7, 80 - whole / 2, 151 - whole][spot / 3]
            for (n, t) in all.enumerated() { y += high[n]; for l in lines(t.0, fonts[n], CGColor(gray: 1, alpha: 1), 94, 1) { put(c, l, [6, 48, 91][spot % 3], y.rounded(), col / 2) }; y += gap }
        }
    }
}

/// The default faces of the chosen set, one after the other.
final class DefaultFaces {
    private let weather: WeatherScreen, clock = ClockScreen(); private var own = [String: CustomScreen](), last: (Picture, Face)?
    init(_ w: WeatherScreen) { weather = w }
    func picture(_ i: Inputs, now: Double) -> (Picture, Face)? {
        let all = i.faces, turn = all.count > 1 ? Int(now / i.every) : 0; own = own.filter { id, _ in all.contains { $0.id == id } }
        for k in 0..<all.count {                               // one that has nothing to show is passed over
            let f = all[(turn + k) % all.count]
            switch f {
            case .clock: last = (clock.picture(now: now), f); return last
            case .weather: if let p = weather.picture(i.sky, rain: i.rainOn, now: now) { last = (p, f); return last }
            case .custom(let c):
                let s = own[c.id] ?? CustomScreen(); own[c.id] = s
                switch s.picture(c, i.sky, now: now) { case .picture(let p): last = (p, f); return last; case .loading: if let l = last, all.contains(l.1) { return l }; case .missing: break }
            }
        }
        last = nil; return nil
    }
    /// Reads the next picture ahead of its turn.
    func prepare(_ i: Inputs, now: Double) { if i.faces.count > 1, i.every - now.truncatingRemainder(dividingBy: i.every) < 4, case .custom(let c) = i.faces[(Int(now / i.every) + 1) % i.faces.count] { FaceArt.shared.get(c.file) } }
}
