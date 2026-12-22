// The picture in the settings: what the keyboard shows right now, or one of the faces. Those stay on the Mac.
import AppKit

/// Tells the settings that a photo or GIF has been read. Apart from `Preview`, which changes many times a second.
final class Gallery: ObservableObject { @Published var version = 0 }

final class Preview: ObservableObject {
    enum Kind: Hashable { case live, song, event, rain, focus, face(String) }
    @Published var live: CGImage?
    @Published var kind = Kind.live { didSet { eye.kind = kind } }
    final class Eye: ObservableObject { @Published var kind = Kind.live }
    let eye = Eye()
    private var own = [String: CustomScreen](), small = [String: (String, CGImage)](); private let clock = ClockScreen(), weather = WeatherScreen(icons: HUD.icons)

    func name(_ hud: HUD) -> String {
        switch kind {
        case .live: return "On your keyboard now"
        case .song: return "Now Playing face"
        case .event: return "Next Event face"
        case .rain: return "Rain Warning face"
        case .focus: return "Focus Timer face"
        case .face(let id): return hud.own.first { $0.id == id }?.name ?? "Face"
        }
    }
    func picture(_ hud: HUD) -> CGImage? {
        let now = Date().timeIntervalSince1970
        switch kind {
        case .live: return live
        case .song:
            var t = Track(title: "Song Title", artist: "Artist", duration: 210, elapsed: 63, at: now, rate: 1, art: Self.cover)
            if let real = hud.track, real.art != nil { t = real; t.playing = true; t.rate = 1; t.at = now; t.elapsed = t.duration > 0 ? min(t.elapsed, t.duration * 0.9) : t.elapsed }
            return PlayerScreen().picture(t, now: now)?.fine
        case .event: return EventScreen().picture(Event(id: "sample", title: "Team Meeting", start: now + 720), now: now).fine
        case .rain: var w = sky(hud, now); w.at = now; w.rainAt = now + 1200; w.snow = false; return RainCard(weather).picture(w, now: now)?.fine
        case .focus: return FocusScreen().picture(hud.timer.begin(now - Double(hud.timer.work) * 17), now: now).fine
        case .face(let id): return hud.own.first { $0.id == id }.flatMap { show($0, hud, now, still: false) }
        }
    }
    /// A small still picture of a default face, for the list.
    func small(_ f: Face, _ hud: HUD) -> CGImage? {
        let now = Date().timeIntervalSince1970, w = sky(hud, now), key = "\(f) \(timeText(now)) \(w)"; if let s = small[f.id], s.0 == key { return s.1 }
        let i: CGImage?; switch f { case .clock: i = clock.picture(now: now).fine; case .weather: i = weather.picture(w, rain: false, now: now)?.fine; case .custom(let c): i = show(c, hud, now, still: true) }
        if let i { small[f.id] = (key, i) }; return i
    }
    private func show(_ c: CustomFace, _ hud: HUD, _ now: Double, still: Bool) -> CGImage? {
        let k = c.id + (still ? "s" : ""), s = own[k] ?? CustomScreen(); own[k] = s; if case .picture(let p) = s.picture(c, sky(hud, now), now: now, still: still) { return p.fine }; return nil }
    private func sky(_ hud: HUD, _ now: Double) -> Weather { if let w = hud.sky, w.fresh(now) { return w }; return Weather(city: hud.city?.name ?? "Your City", temperature: 24, high: 28, low: 19, code: 2, day: true, at: now) }

    private static let cover: CGImage = {
        let c = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.scaleBy(x: 1, y: -1); c.translateBy(x: 0, y: -96)
        gradient(c, [0xFF9A5A, 0xD9487D, 0x4B2A7B], end: 96); c.setFillColor(rgb(0xFFE2A0)); c.fillEllipse(in: CGRect(x: 30, y: 24, width: 36, height: 36)); c.setFillColor(rgb(0x2C1B52)); c.fill(CGRect(x: 0, y: 66, width: 96, height: 30)); return c.makeImage()!
    }()
}
