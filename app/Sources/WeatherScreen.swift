// What the keyboard's screen shows while nothing plays. It changes only when the weather does.
import AppKit

func degrees(_ t: Double) -> String { "\(Int(t.rounded()))°" }

/// The same "random" numbers every time, so that a redraw changes nothing that did not change.
private struct Dice { var s: UInt64; mutating func roll(_ a: CGFloat, _ b: CGFloat) -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return a + (b - a) * CGFloat(s >> 40) / CGFloat(1 << 24) } }

/// The landscape behind the numbers, by WMO weather code.
enum Sky {
    case clear, clouds, overcast, fog, drizzle, rain, downpour, snow, storm
    init(_ code: Int) {
        switch code {
        case 0, 1: self = .clear
        case 2: self = .clouds
        case 45, 48: self = .fog
        case 51...57: self = .drizzle
        case 65, 67, 82: self = .downpour
        case 61...66, 80, 81: self = .rain
        case 71...77, 85, 86: self = .snow
        case 95...99: self = .storm
        default: self = .overcast
        }
    }
    /// Icons and where they go, from back to front.
    func icons(_ day: Bool) -> [(String, CGRect)] {
        let all = CGRect(x: 15, y: 15, width: 66, height: 66)          // below the date and time
        switch self {
        case .clear: return [(day ? "sun" : "crescent_moon", all)]
        case .clouds: return day ? [("sun_behind_cloud", all)] : [("crescent_moon", CGRect(x: 42, y: 17, width: 41, height: 41)), ("cloud", CGRect(x: 13, y: 22, width: 56, height: 56))]
        case .overcast, .fog: return [("cloud", all)]
        case .drizzle, .rain, .downpour: return [("cloud_with_rain", all)]
        case .snow: return [("cloud_with_snow", all)]
        case .storm: return [("cloud_with_lightning_and_rain", all)]
        }
    }
    /// Sky from top to bottom, then the far and the near hills.
    private func colors(_ day: Bool) -> [Int] {
        switch self {
        case .clear: return day ? [0x1565D8, 0x3F9BF0, 0xA6DDFB, 0x3E9C6C, 0x1F7A55] : [0x070B2A, 0x1B2160, 0x51408F, 0x1C2350, 0x10163A]
        case .clouds: return day ? [0x2A73CF, 0x5CA6E8, 0xB9DEF5, 0x4A9775, 0x2B7559] : [0x0C1233, 0x232C62, 0x4C4C8A, 0x1E2750, 0x121A3A]
        case .overcast: return day ? [0x4F6A86, 0x7990A8, 0xA9B9C8, 0x567769, 0x3D5D51] : [0x151C2E, 0x2A3550, 0x46536F, 0x202B40, 0x151D2E]
        case .fog: return day ? [0x6D7F8E, 0x8C9BA7, 0xABB6BD, 0x7F918F, 0x647775] : [0x1D2632, 0x36424F, 0x515D69, 0x303C47, 0x232D37]
        case .drizzle: return day ? [0x3D638A, 0x5F87AB, 0x93B2C9, 0x457566, 0x2D5A4E] : [0x101A30, 0x24365A, 0x3E5679, 0x1B2A44, 0x111C30]
        case .rain: return day ? [0x2C4A6E, 0x486D93, 0x7596B3, 0x356157, 0x22493F] : [0x0C1528, 0x1C2D4C, 0x33496A, 0x16243B, 0x0D1727]
        case .downpour: return day ? [0x1F3550, 0x34526F, 0x58758E, 0x294B45, 0x193631] : [0x080F1D, 0x15223A, 0x283A55, 0x111C2E, 0x0A111D]
        case .snow: return day ? [0x4C75A3, 0x7FA5C9, 0xBDD5E6, 0xA9C4DA, 0x6F93B5] : [0x111B3A, 0x2A3B6B, 0x5B6E9E, 0x6479A3, 0x40547F]
        case .storm: return day ? [0x5B4B88, 0x8B76B4, 0xBFA6D2, 0x4A4470, 0x322E52] : [0x2B2150, 0x5C4990, 0x8570B4, 0x2A2450, 0x1A1636]
        }
    }
    func draw(_ c: CGContext, day: Bool) {
        let k = colors(day), space = CGColorSpace(name: CGColorSpace.sRGB)!; var dice = Dice(s: 7)
        gradient(c, Array(k[0...2]), end: 138)
        func glow(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Int, _ a: CGFloat) {
            c.drawRadialGradient(CGGradient(colorsSpace: space, colors: [rgb(color, a), rgb(color, 0)] as CFArray, locations: [0, 1])!, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: []) }
        func cloud(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat, _ a: CGFloat) {
            c.setFillColor(CGColor(gray: 1, alpha: a)); let p = CGMutablePath(); for (dx, dy, r) in [(-10, 0, 5), (-3, -4, 7), (6, -2, 6), (12, 1, 4)] as [(CGFloat, CGFloat, CGFloat)] { p.addEllipse(in: CGRect(x: x + (dx - r) * s, y: y + (dy - r) * s, width: 2 * r * s, height: 2 * r * s)) }
            p.addRoundedRect(in: CGRect(x: x - 15 * s, y: y, width: 31 * s, height: 5 * s), cornerWidth: 2.5 * s, cornerHeight: 2.5 * s); c.addPath(p); c.fillPath(using: .winding) }
        if !day, [.clear, .clouds].contains(self) { for i in 0..<(self == .clear ? 46 : 24) { let r: CGFloat = i % 7 == 0 ? 1.6 : 1; c.setFillColor(CGColor(gray: 1, alpha: dice.roll(0.35, 0.95))); c.fillEllipse(in: CGRect(x: dice.roll(1, 94), y: dice.roll(2, 118), width: r, height: r)) } }
        switch self {
        case .clear: glow(48, 45, 62, day ? 0xFFF3B0 : 0xA9B4FF, day ? 0.75 : 0.35)
        case .clouds: glow(56, 40, 54, day ? 0xFFF3B0 : 0xA9B4FF, day ? 0.45 : 0.25); cloud(14, 92, 1.1, day ? 0.4 : 0.1); cloud(84, 112, 1.2, day ? 0.35 : 0.08)
        case .overcast: cloud(10, 16, 1.7, 0.12); cloud(84, 30, 1.8, 0.12); cloud(10, 94, 1.5, 0.12); cloud(88, 108, 1.4, 0.12)
        case .storm: glow(48, 45, 58, 0xF0E0FF, day ? 0.55 : 0.4)
        default: break
        }
        func hills(_ y: CGFloat, _ a: CGFloat, _ b: CGFloat, _ color: Int) { let p = CGMutablePath(); p.move(to: CGPoint(x: 0, y: y + a)); p.addCurve(to: CGPoint(x: 96, y: y + b), control1: CGPoint(x: 30, y: y - 12), control2: CGPoint(x: 62, y: y + 14)); p.addLine(to: CGPoint(x: 96, y: 160)); p.addLine(to: CGPoint(x: 0, y: 160)); c.addPath(p); c.setFillColor(rgb(color)); c.fillPath() }
        hills(127, 4, -4, k[3]); hills(135, -3, 2, k[4])
        func streaks(_ n: Int, _ length: CGFloat, _ a: CGFloat) { c.setStrokeColor(rgb(0xCFE6FF, a)); c.setLineWidth(1); c.setLineCap(.round); for _ in 0..<n { let x = dice.roll(0, 102), y = dice.roll(0, 150); c.move(to: CGPoint(x: x, y: y)); c.addLine(to: CGPoint(x: x - length * 0.35, y: y + length)) }; c.strokePath() }
        switch self {
        case .drizzle: streaks(26, 5, 0.35)
        case .rain: streaks(40, 9, 0.4)
        case .downpour: streaks(70, 13, 0.42)
        case .storm: streaks(34, 10, 0.3)
        case .snow: for i in 0..<48 { let r: CGFloat = [1.4, 2, 2.8][i % 3]; c.setFillColor(CGColor(gray: 1, alpha: dice.roll(0.45, 0.95))); c.fillEllipse(in: CGRect(x: dice.roll(0, 94), y: dice.roll(0, 156), width: r, height: r)) }
        case .fog: for (i, y) in stride(from: CGFloat(70), to: 146, by: 11).enumerated() { c.setFillColor(CGColor(gray: 1, alpha: day ? 0.16 : 0.08)); let x: CGFloat = i % 2 == 0 ? -12 : 14; c.addPath(CGPath(roundedRect: CGRect(x: x, y: y, width: 94, height: 6), cornerWidth: 3, cornerHeight: 3, transform: nil)); c.fillPath() }
        default: break
        }
    }
}

final class WeatherScreen {
    private let folder: URL, cache = Cache()
    init(icons: URL) { folder = icons }
    /// nil without weather, or when it is too old. With `rain`, a coming shower takes the place of the high and low.
    func picture(_ w: Weather?, rain: Bool = true, now: Double) -> Picture? {
        guard let w, w.fresh(now) else { return nil }
        let wet = rain ? w.wet(now).map { "\(w.snow ? "Snow" : "Rain") \($0)" } : nil, range = wet ?? "H \(degrees(w.high))  L \(degrees(w.low))"
        let k = [w.city, "\(w.code) \(w.day)", degrees(w.temperature), range, dateText(now), timeText(now)].joined(separator: "\n")
        return cache.get(k) { draw(w, range, now) }
    }
    func icon(_ name: String) -> CGImage? { CGImageSourceCreateWithURL(folder.appendingPathComponent(name + "_3d.png") as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) } }
    func icons(_ c: CGContext, _ sky: Sky, _ day: Bool) {
        c.saveGState(); shadow(c, 2, 5, 0.3); for (n, r) in sky.icons(day) { if let i = icon(n) { image(c, i, r) } }; c.restoreGState()
    }
    private func draw(_ w: Weather, _ range: String, _ now: Double) -> Picture { paint(dither: true) { c in
        let sky = Sky(w.code), white = CGColor(gray: 1, alpha: 1); sky.draw(c, day: w.day); icons(c, sky, w.day)
        shadow(c, 1, 3, 0.55)      // readable on every sky
        for l in lines(dateText(now), round(8.5, .semibold), white, 60, 1) { put(c, l, 6, 14, 0) }; for l in lines(timeText(now), round(8.5, .semibold), white, 40, 1) { put(c, l, 91, 14, 1) }
        for l in lines(degrees(w.temperature), fit(degrees(w.temperature), 82, 29) { round($0, .bold) }, white, 96, 1) { put(c, l, 52, 102, 0.5) }     // the degree sign hangs out a little
        for l in lines(range, fit(range, 90, 12) { round($0, .semibold) }, white, 94, 1) { put(c, l, 49, 118, 0.5) }
        let name = lines(w.city, round(12.5, .bold), white, 92, 2)
        for (i, l) in name.enumerated() { put(c, l, 48, (name.count == 1 ? 149 : 142) + 13 * CGFloat(i), 0.5) }
    } }
}
