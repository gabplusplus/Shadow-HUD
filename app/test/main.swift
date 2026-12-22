// Runs the app's own code (without its menu and without USB code) against the emulated keyboard, on the emulator's clock.
import CoreGraphics
import Foundation
import ImageIO
setvbuf(stdout, nil, _IOLBF, 0)
func cover(_ seed: Int, _ w: Int = 160, _ h: Int = 160) -> CGImage {        // busy on purpose: photos do not compress
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; var r = seed
    for x in stride(from: 0, to: w, by: 2) { for y in stride(from: 0, to: h, by: 2) { r = (r &* 1103515245 &+ 12345) & 0x7FFFFFFF; let n = Double(r >> 16 & 255) / 900
        c.setFillColor(CGColor(srgbRed: Double(x) / Double(w) * 0.7 + n, green: Double(seed % 3) / 4 + n, blue: Double(y) / Double(h) * 0.7 + n, alpha: 1)); c.fill(CGRect(x: x, y: y, width: 2, height: 2)) } }
    return c.makeImage()!
}
let what0 = CommandLine.arguments[1], red = cover(1), wide = cover(2, 160, 90)
func a(_ at: Double, _ rate: Double) -> Track { Track(title: "First Song", artist: "The Demo Band", duration: 210, elapsed: 60, at: at, rate: rate, app: "com.spotify.client", art: red) }
func b(_ el: Double, _ at: Double, _ rate: Double, _ art: Bool) -> Track { Track(title: "A Much Longer Title That Cannot Possibly Fit (Extended Mix)", artist: "Somebody & The Very Long Orchestra", duration: 4000, elapsed: el, at: at, rate: rate, app: "com.google.Chrome", art: art ? wide : nil) }
func track(_ what: String, _ t: Double) -> Track? {                         // seconds since the start
    switch what {
    case "day": switch t {
        case ..<8: return a(0, 1); case ..<9: return nil                    // a gap between two songs
        case ..<9.6: return b(3590, 9, 1, false); case ..<15: return b(3590, 9, 1, true)
        case ..<18: return b(3596, 15, 0, true); case ..<22: return b(3596, 18, 1, true)       // a short pause
        case ..<80: return b(3600, 22, 0, true); case ..<82: return nil; default: return a(82, 1) }
    case "weather": return t < 5 ? nil : a(5, t < 20 ? 1 : 0)              // plays from second 5 to 20
    case "cards": return t < 30 ? nil : a(30, 1)
    case "scroll": let end = 34.0; return Track(title: "A Much Longer Title That Cannot Possibly Fit (Extended Mix)", artist: "Somebody", duration: 210, elapsed: t < end ? 60 : 60 + end, at: t < end ? 0 : end, rate: t < end ? 1 : 0, app: "com.apple.Music", art: red)
    case "ended": return Track(title: "Still Says It Plays", artist: "", duration: 66, elapsed: 60, at: 0, rate: 1, app: "com.apple.Safari")
    case "never": return Track(title: "A Paused Video", artist: "", duration: 343, elapsed: 0, at: -500, rate: 0, app: "com.apple.Safari")
    default: return a(0, 1) }
}
let icons = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../Assets/weather-icons")
// Own faces, with files made here
let store = FileManager.default.temporaryDirectory.appendingPathComponent("hudtest-\(getpid())"); FaceFiles.folder = store.appendingPathComponent("Faces"); try FileManager.default.createDirectory(at: store, withIntermediateDirectories: true)
func file(_ name: String, _ type: String, _ frames: [CGImage], _ delay: Double = 0.1, turned: Int? = nil) -> URL {
    let u = store.appendingPathComponent(name), d = CGImageDestinationCreateWithURL(u as CFURL, type as CFString, frames.count, nil)!
    for f in frames { CGImageDestinationAddImage(d, f, (frames.count > 1 ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] : turned.map { [kCGImagePropertyOrientation: $0] as [CFString: Any] } ?? [:]) as CFDictionary) }; CGImageDestinationFinalize(d); return u }
/// A busy background with a moving square; with `wild` everything changes in every frame.
func film(_ n: Int, _ w: Int, _ h: Int, wild: Bool) -> [CGImage] { let back = cover(4, w, h); return (0..<n).map { i in let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.draw(wild ? cover(100 + i, w, h) : back, in: CGRect(x: 0, y: 0, width: w, height: h)); c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: i * w / n, y: h / 3, width: w / 4, height: w / 4)); return c.makeImage()! } }
func face(_ u: URL, _ m: CustomFace.Motion = .balanced, _ e: [Complication] = [Complication(kind: .time, spot: 7, large: true)]) -> CustomFace { var f = try! FaceFiles.add(u); f.motion = m; f.extras = e; return f }
func drawn(_ s: CustomScreen, _ f: CustomFace, _ now: Double, _ sky: Weather? = nil, still: Bool = false) -> Picture? { for _ in 0..<2000 { switch s.picture(f, sky, now: now, still: still) { case .picture(let p): return p; case .missing: return nil; case .loading: usleep(2000) } }; return nil }
let album: [Face] = what0 != "faces" ? [] : [.clock, .custom(face(file("a.jpg", "public.jpeg", [cover(5, 600, 400)]))), .custom(CustomFace(name: "Gone", file: "gone.png")), .custom(face(file("b.gif", "com.compuserve.gif", film(20, 160, 200, wild: true)), .smooth)), .custom(face(file("c.gif", "com.compuserve.gif", film(20, 200, 160, wild: false)), .balanced))]
func inputs(_ what: String, _ t: Double) -> Inputs {
    if what == "faces" { return Inputs(track: t < 52 ? nil : a(52, t < 56 ? 1 : 0), faces: album, every: 10) }
    var i = Inputs(track: track(what, t), sky: sky(what, t)); guard what == "cards" else { return i }
    i.sky = Weather(city: "Sample City", temperature: 9, high: 12, low: 5, code: 3, day: true, at: 0); i.sky!.rainAt = 1500
    if t >= 20 { i.events = [Event(id: "a", title: "Dentist", start: 860, color: 0x34C759)] }; if t >= 45 { i.events.insert(Event(id: "b", title: "Standup with the whole team", start: 335), at: 0) }
    if t >= 70 { i.focus = Focus(start: 70, work: 20, rest: 15) }; return i
}
func sky(_ what: String, _ t: Double) -> Weather? { what == "weather" ? Weather(city: "Sample City", temperature: t < 45 ? 9.4 : 10.2, high: 12, low: -3.6, code: 2, day: true, at: 75 - Weather.keep) : nil }   // too old from second 75 on
/// Checks that need no keyboard and no network.
func offline() -> Never {
    var bad = 0; func ok(_ n: String, _ v: Bool) { print(v ? "ok   " : "FAIL ", n); if !v { bad += 1 } }
    let good = #"{"current":{"time":1797946200,"interval":900,"temperature_2m":9.5,"weather_code":2,"is_day":1},"daily":{"time":[1797894000],"temperature_2m_max":[9.1],"temperature_2m_min":[5]}}"#
    func w(_ s: String) -> Weather? { Weather(json: Data(s.utf8), city: "X") }
    ok("a forecast is read, and the high is never below the temperature now", w(good) == Weather(city: "X", temperature: 9.5, high: 9.5, low: 5, code: 2, day: true, at: 1797946200))
    ok("broken or incomplete answers are refused", ["", "[]", "{}", "null", "<html>", good.replacingOccurrences(of: "[9.1]", with: "[null]"), good.replacingOccurrences(of: "[5]", with: "[]"), good.replacingOccurrences(of: "9.5", with: "\"9\""), good.replacingOccurrences(of: "9.5", with: "1e300"), String(good.dropLast())].allSatisfy { w($0) == nil })
    let cities = City.list(json: Data(#"{"results":[{"name":"Paris","latitude":48.85341,"longitude":2.3488,"country":"France","admin1":"Île-de-France Region"},{"name":"Singapore","latitude":1.29,"longitude":103.85,"country":"Singapore"},{"name":"Broken"}]}"#.utf8))
    ok("cities are read", cities?.map(\.full) == ["Paris, Île-de-France Region, France", "Singapore"])
    ok("no such city, and an error", City.list(json: Data("{}".utf8)) == [] && City.list(json: Data(#"{"error":true}"#.utf8)) == nil && City.list(json: Data("x".utf8)) == nil)
    let s = WeatherScreen(icons: icons); var missing = Set<String>(); for c in -1...100 { for d in [true, false] { for (n, _) in Sky(c).icons(d) where s.icon(n) == nil { missing.insert(n) } } }
    ok("every weather icon exists \(missing.sorted())", missing.isEmpty)
    var most = 0, odd = [Int](); for c in [0, 2, 3, 45, 53, 61, 65, 73, 95] { for d in [true, false] { let w = Weather(city: "Santiago de Compostela", temperature: -12, high: 104, low: -18, code: c, day: d, at: 0), p = s.picture(w, now: 0)!
        var n = 0, x = 0; while x < 96 { var k = 1; while x + k < 96, LiveScreen.pack(p, Box(x: x, y: 0, w: k + 1, h: 160)).count <= 4084 { k += 1 }; x += k; n += 1 }; most = max(most, n); if WeatherScreen(icons: icons).picture(w, now: 0) != p { odd.append(c) } } }
    ok("a sky takes at most 9 pages (\(most)) and is drawn the same every time", most <= 9 && odd.isEmpty)
    let x = Weather(city: "X", temperature: 9.5, high: 10, low: 5, code: 2, day: true, at: 1000); ok("old weather is not shown", s.picture(x, now: 1000 + 7199) != nil && s.picture(x, now: 1000 + 7201) == nil && s.picture(nil, now: 0) == nil)
    ok("no minus zero", degrees(-0.4) == "0°" && degrees(-3.6) == "-4°")
    // The title of a song.
    ok("a title that fits stays, a long one waits, passes once and rests", PlayerScreen.scroll(90, 50) == 0 && [0, 5, 6, 9.9, 10, 17.9, 19].map { PlayerScreen.scroll(120, $0) } == [0, 0, 30, 147, 0, 0, 30])
    var worst = 0, moved = 0, slow = 0.0, seen = 0
    for name in ["A Much Longer Title That Cannot Possibly Fit (Extended Mix)", "ÅÉÎÕÜ ģjpqy ÅÉÎÕÜ ģjpqy ÅÉÎÕÜ", "とても長い曲のタイトルがここに入ります", "🎉🎶 Party 🎉🎶 Party 🎉🎶 Party", "WWWWWWWWWWWWWWWWWWWWWWWW"] {
        let p = PlayerScreen(); var last: Picture?; let t0 = 1000.0
        for i in 0..<60 { let now = t0 + 5.2 + Double(i) * 0.17 - (i == 0 ? 5.2 : 0), one = Track(title: name, artist: "Artist", duration: 0, elapsed: 0, at: t0, rate: 0.0001, app: "", art: red), c = Date()
            let n = p.picture(one, now: now)!; slow += Date().timeIntervalSince(c); seen += 1; if let l = last, l != n { moved += 1; let g = LiveScreen.plan(from: l, to: n); worst = max(worst, g.count); if g.contains(where: { $0.0.y < 90 || $0.0.y + $0.0.h > 115 }) { worst = 99 } }; last = n } }
    ok("each step of a scrolling title takes one page (\(worst)) and touches nothing else, \(moved) steps, \(String(format: "%.1f", slow / Double(seen) * 1000)) ms each", worst == 1 && moved > 250)
    // Rain. Each step is what falls in the 15 minutes before its time.
    func rain(_ mm: String, _ codes: String = "[2,2,2,2,2]", now code: Int = 2) -> Weather? { w(#"{"current":{"time":9000,"temperature_2m":9,"weather_code":\#(code),"is_day":1},"daily":{"temperature_2m_max":[9],"temperature_2m_min":[5]},"minutely_15":{"time":[9000,9900,10800,11700,12600],"precipitation":\#(mm),"weather_code":\#(codes)}}"#) }
    ok("coming rain is found, with its start", rain("[0,0,0,0.3,1]")?.rainAt == 10800 && rain("[0,0,0,0.3,1]")?.snow == false && rain("[0,0,0.2,0,0]", "[2,2,73,2,2]")?.snow == true && rain("[0,0,0.2,0,0]")?.rainAt == 9900)
    ok("no warning when dry, for traces, or when it rains already", rain("[0,0,0,0,0]")?.rainAt == nil && rain("[0,0,0,0.05,0]")?.rainAt == nil && rain("[0,0.4,0.4,0,0]")?.rainAt == nil && rain("[0,0,0.4,0,0]", now: 61)?.rainAt == nil)
    ok("broken rain data leaves the weather intact", ["[]", "[null,null,null,null,null]", "\"x\"", "[0,0,0]"].allSatisfy { rain($0) != nil && rain($0)!.rainAt == nil })
    var wet = x; wet.rainAt = 10000; ok("the wait is rounded to 5 minutes, up to an hour", wet.wet(8800) == "in 20 min" && wet.wet(8930) == "in 20 min" && wet.wet(9950) == "in 5 min" && wet.wet(6000) == nil && wet.wet(10000) == nil)
    let f = Focus(start: 100); ok("focus, break, over", f.phase(1599) == .work && f.phase(1600) == .rest && f.phase(1899) == .rest && f.phase(1900) == .over && f.end(100) == 1600 && f.end(1700) == 1900)
    let short = FocusPlan(work: 1, rest: 0).begin(0); ok("a timer without a break ends after its work", short.phase(59) == .work && short.phase(60) == .over && FocusScreen().picture(short, now: 60) != FocusScreen().picture(FocusPlan(work: 1, rest: 1).begin(-60), now: 60))
    func plans(_ s: String) -> [FocusPlan] { FocusPlan.list(Data(s.utf8)) }
    ok("saved timers are read, broken ones are left out", plans(#"[{"work":40,"rest":0},{"work":0,"rest":5},{"work":999,"rest":5}]"#).map(\.short) == ["40"] && plans("x") == FocusPlan.standard && plans("[]") == FocusPlan.standard && FocusPlan.list(nil) == FocusPlan.standard)
    ok("a preview picture has the full detail", FocusScreen().picture(short, now: 1).fine.map { $0.width == 288 && $0.height == 480 } == true)
    // Own faces
    let turned = face(file("turned.jpg", "public.jpeg", [cover(3, 300, 200)], turned: 6)), size = CGImageSourceCreateWithURL(FaceFiles.folder.appendingPathComponent(turned.file) as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    ok("a photo is copied upright", size?.width == 200 && size?.height == 300 && !turned.moves)
    try! Data("not a picture".utf8).write(to: store.appendingPathComponent("x.png")); try! Data().write(to: store.appendingPathComponent("y.gif")); let cut = file("cut.gif", "com.compuserve.gif", film(9, 120, 90, wild: false)); try! Data(contentsOf: cut).prefix(4000).write(to: store.appendingPathComponent("cut2.gif"))
    ok("other files are refused", ["x.png", "y.gif", "none.png"].allSatisfy { (try? FaceFiles.add(store.appendingPathComponent($0))) == nil })
    let half = try? FaceFiles.add(store.appendingPathComponent("cut2.gif")); ok("half a GIF is refused or shown as far as it goes", half.map { drawn(CustomScreen(), $0, 0) != nil } ?? true)
    ok("a missing file is noticed", drawn(CustomScreen(), CustomFace(name: "", file: "gone.png"), 0) == nil)
    var budget = [String]()
    for wild in [true, false] { let base = face(file("w\(wild).gif", "com.compuserve.gif", film(24, 160, 160, wild: wild), 0.05)); ok("a GIF is known by its frames", base.moves)
        for m in CustomFace.Motion.allCases { for fill in [true, false] { var f = base; f.motion = m; f.fill = fill; let s = CustomScreen(); var old = drawn(s, f, 1000)!, most = 0, seen = [[UInt16]](), t = 1000.0
            for _ in 0..<24 { t += m.every; let p = drawn(s, f, t)!; most = max(most, LiveScreen.plan(from: old, to: p).count); if !seen.contains(p.pixels) { seen.append(p.pixels) }; old = p }
            if most > m.pages || seen.count < 6 { budget.append("\(wild) \(m) \(fill): \(most) pages, \(seen.count) pictures") } } } }
    ok("no step of a GIF takes more pages than its setting allows \(budget)", budget.isEmpty)
    let long = face(file("long.gif", "com.compuserve.gif", (0..<400).map { cover($0 % 7, 60, 60) }, 0.1)), c0 = Date(); if case .ready(let art)? = { _ = drawn(CustomScreen(), long, 0); return FaceArt.shared.get(long.file) }() as FaceArt.State? { ok("a long GIF is thinned out: \(art.frames.count) frames for \(art.length) s, read in \(Int(Date().timeIntervalSince(c0) * 1000)) ms", art.frames.count == 100 && abs(art.length - 40) < 0.5) } else { ok("a long GIF is read", false) }
    var bare = turned; bare.extras = []; let plain = drawn(CustomScreen(), bare, 1000)!
    func ink(_ e: [Complication]) -> Box? { var f = turned; f.extras = e; let p = drawn(CustomScreen(), f, 1000, x)!; let d = LiveScreen.changed(from: plain, to: p); return d.isEmpty ? nil : LiveScreen.around(d) }
    let middle = (3...5).map { ink([Complication(kind: .date, spot: $0, large: false)])! }; ok("a complication goes where it should, inside the screen", middle[0].x < 10 && middle[2].x + middle[2].w > 86 && middle.allSatisfy { $0.y > 60 && $0.y + $0.h < 100 && $0.x > 0 && $0.x + $0.w < 96 })
    ok("no weather, no temperature", { var f = turned; f.extras = [Complication(kind: .weather, spot: 0, large: true)]; return drawn(CustomScreen(), f, 1000) == plain && drawn(CustomScreen(), f, 1000, x) != plain }())
    func turns(_ faces: [Face], _ sky: Weather? = nil) -> [String] { let d = Director(icons: icons); var out = [String](); for t in stride(from: 0.0, to: 40, by: 5) { _ = d.picture(Inputs(sky: sky, faces: faces, every: 10), now: t); out.append(d.shown.rawValue) }; return out }
    _ = drawn(CustomScreen(), bare, 0); var sun = x; sun.at = 0
    ok("a face set takes turns", turns([.clock, .custom(bare)]) == ["clock", "clock", "custom", "custom", "clock", "clock", "custom", "custom"] && turns([.weather, .clock], sun) == ["weather", "weather", "clock", "clock", "weather", "weather", "clock", "clock"])
    ok("a face with nothing to show is passed over, and no faces show nothing", turns([.weather, .clock]) == Array(repeating: "clock", count: 8) && turns([]) == Array(repeating: "nothing", count: 8))
    ok("songs can be switched off", { let d = Director(icons: icons); _ = d.picture(Inputs(track: a(0, 1), songOn: false, faces: [.clock]), now: 1); return d.shown == .clock }())
    FaceFiles.remove(turned); ok("removing a face removes its file", !FileManager.default.fileExists(atPath: FaceFiles.folder.appendingPathComponent(turned.file).path))
    // Reminders over a song, on a simulated clock.
    func run(_ from: Double, _ to: Double, _ make: (Double) -> Inputs) -> [String] { let d = Director(icons: icons); var out = [String](), last = ""; for t in stride(from: from, to: to, by: 5) { _ = d.picture(make(t), now: t); if d.shown.rawValue != last { last = d.shown.rawValue; out.append("\(last) \(Int(t))") } }; return out }
    let radio = Track(title: "Radio", artist: "", duration: 0, elapsed: 0, at: 0, rate: 1, art: red), late = Event(id: "e", title: "E", start: 1000)
    let e = run(0, 1300) { t in Inputs(track: radio, events: late.near(t) ? [late] : []) }; ok("an event interrupts a song 15 and 5 minutes before and at the start \(e)", e == ["song 0", "event 100", "song 110", "event 700", "song 710", "event 1000", "song 1010"])
    let alone = run(0, 1300) { t in Inputs(events: [late]) }; ok("without a song it stays until 2 minutes after the start \(alone)", alone == ["nothing 0", "event 100", "nothing 1120"])
    func shower(_ on: Bool) -> [String] { run(0, 9000) { t in var i = Inputs(), w = x; w.at = t; w.rainAt = t < 1000 ? 2500 : t < 1200 ? nil : t < 2000 ? 2600 : 8000; i.sky = w; i.rainOn = on; return i } }
    ok("one rain warning per spell, half an hour ahead, although the forecast wavers \(shower(true))", shower(true) == ["weather 0", "rain 700", "weather 710", "rain 6200", "weather 6210"] && shower(false) == ["weather 0"])
    let slept = run(5000, 5100) { _ in Inputs(sky: nil, focus: Focus(start: 0)) }, done = run(1700, 1900) { _ in Inputs(focus: Focus(start: 0)) }
    ok("the end of a break is shown, but not long after \(done) \(slept)", done == ["focus 1700", "over 1800", "nothing 1810"] && slept == ["nothing 5000"]); try? FileManager.default.removeItem(at: store); exit(bad == 0 ? 0 : 1)
}
if CommandLine.arguments[1] == "offline" { offline() }
for case .custom(let f) in album { _ = drawn(CustomScreen(), f, 0) }          // files load in real time, but the emulated clock may run faster
let timer = try connect(), what = CommandLine.arguments[1], length = Double(CommandLine.arguments[2])!
let keyboard = KeyboardScreen(connect: { try connect() }), director = Director(icons: icons), start = timer.now(); var known: KeyboardState?, shown = ""
while true {
    let began = timer.now(), t = Double(began - start) / 1000; if t > length { break }
    keyboard.update(director.picture(inputs(what, t), now: t), now: t, asleep: what == "nap" && t >= 80 && t < 90); if director.shown.rawValue != shown { shown = director.shown.rawValue; print(String(format: "at %.1f", t), shown) }
    if keyboard.state != known { known = keyboard.state; print(String(format: "%6.1f s  ", t), known!) }
    timer.sleep(max(10, 100 - (timer.now() - began)))
}
keyboard.rest(); try? FileManager.default.removeItem(at: store); print("end")
