// Decides which face the keyboard's screen shows. A running focus timer comes first, then the song, the next event and the default faces.
// Reminders cover all of them for a few seconds.
import Foundation

struct Inputs {
    var track: Track?, sky: Weather?, events = [Event](), focus: Focus?
    var songOn = true, rainOn = true, faces: [Face] = [.weather], every = 60.0
}

final class Director {
    enum Shown: String { case nothing, song, weather, clock, custom, event, rain, focus, over }
    private enum Card { case event(Event), rain(Weather), over(Focus) }
    static let card = 10.0                                     // seconds a reminder stays
    private let player = PlayerScreen(), weather: WeatherScreen, event = EventScreen(), rain: RainCard, timer = FocusScreen(), standard: DefaultFaces
    private var cards = [Card](), until = 0.0, reminded = [String: Int](), lastRain = -Double.infinity, dry = true, finished: Double?
    private(set) var shown = Shown.nothing
    init(icons: URL) { weather = WeatherScreen(icons: icons); rain = RainCard(weather); standard = DefaultFaces(weather) }

    func picture(_ i: Inputs, now: Double) -> Picture? {
        let song = i.songOn ? player.picture(i.track, now: now) : nil, next = i.events.first { $0.near(now) }, focus = i.focus.flatMap { $0.phase(now) == .over ? nil : $0 }
        remind(i, now, covered: song != nil || focus != nil, next)
        if let c = cards.first {
            if until == 0 { until = now + Self.card }
            if now < until, until - now <= Self.card, let p = draw(c, now) { return p }
            cards.removeFirst(); until = 0; return picture(i, now: now)
        }
        if let f = focus { shown = .focus; return timer.picture(f, now: now) }
        if let p = song { shown = .song; return p }
        if let e = next { shown = .event; return event.picture(e, now: now) }
        standard.prepare(i, now: now)
        if let (p, f) = standard.picture(i, now: now) { switch f { case .weather: shown = .weather; case .clock: shown = .clock; case .custom: shown = .custom }; return p }
        shown = .nothing; return nil
    }
    private func draw(_ c: Card, _ now: Double) -> Picture? {
        switch c {
        case .event(let e): shown = .event; return event.picture(e, now: now)
        case .rain(let w): shown = .rain; return rain.picture(w, now: now)
        case .over(let f): shown = .over; return timer.picture(f, now: now)
        }
    }
    private func remind(_ i: Inputs, _ now: Double, covered: Bool, _ next: Event?) {
        // Events: 15 and 5 minutes before and at the start, but only where the event is not on the screen anyway.
        reminded = reminded.filter { k, _ in i.events.contains { $0.id == k } }
        if let e = next { let step = [0, 5, 15].first { e.minutes(now) <= $0 }!; if step < reminded[e.id] ?? 99 { reminded[e.id] = step; if covered { cards.append(.event(e)) } } }
        // Rain: half an hour ahead, once per spell, and not more than once an hour, because forecasts waver.
        if let w = i.sky, w.fresh(now) {
            if w.wet(now) == nil { dry = true } else if i.rainOn, dry, w.rainAt! - now <= 1800, now - lastRain > 3600 { dry = false; lastRain = now; cards.append(.rain(w)) }
        }
        if let f = i.focus, f.phase(now) == .over, finished != f.start { finished = f.start; if now - f.end(now) < 60 { cards.append(.over(f)) } }     // not after the Mac slept through it
    }
}
