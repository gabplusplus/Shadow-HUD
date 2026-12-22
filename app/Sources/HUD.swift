// What the app knows and does. The settings panel shows it; a background thread draws on the keyboard.
import SwiftUI
import os

final class HUD: ObservableObject {
    static let icons = Bundle.main.resourceURL!.appendingPathComponent("weather-icons")
    let preview = Preview(), gallery = Gallery(), search = CitySearch(), editor = TimerEditor()
    @Published var symbol = MenuSymbol(rawValue: UserDefaults.standard.integer(forKey: "symbol")) ?? .keyboard { didSet { UserDefaults.standard.set(symbol.rawValue, forKey: "symbol") } }
    @Published var shown = Director.Shown.nothing
    @Published var sky: Weather?
    @Published var skyFailed = false
    @Published var focusLine: String?                          // nil when the focus timer is not running
    @Published private(set) var timers = FocusPlan.list(UserDefaults.standard.data(forKey: "timers")) { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(timers), forKey: "timers") } }
    @Published var timer = FocusPlan.standard[0] { didSet { UserDefaults.standard.set(try? JSONEncoder().encode([timer]), forKey: "timer") } }
    @Published var calendarRefused = false
    @Published var songOn = saved("song", true) { didSet { UserDefaults.standard.set(songOn, forKey: "song"); follow() } }
    // Faces: own photos and GIFs, the sets, and the set in use
    @Published var own: [CustomFace] = stored("faces") ?? [] { didSet { Self.store(own, "faces"); follow() } }
    @Published var sets: [FaceSet] = stored("sets") ?? [] { didSet { Self.store(sets, "sets"); follow() } }
    @Published var setID = UserDefaults.standard.string(forKey: "set") ?? "" { didSet { UserDefaults.standard.set(setID, forKey: "set"); follow() } }
    @Published var tab = Tab.faces
    @Published var editing: String?                            // the own face being edited
    @Published var faceNote: String?
    enum Tab: String, CaseIterable { case faces, activities, settings }
    private static func stored<T: Decodable>(_ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func store<T: Encodable>(_ v: T, _ key: String) { UserDefaults.standard.set(try? JSONEncoder().encode(v), forKey: key) }
    @Published var rainOn = saved("rain", true) { didSet { UserDefaults.standard.set(rainOn, forKey: "rain"); follow() } }
    @Published var calendarOn = saved("calendar", false) { didSet { UserDefaults.standard.set(calendarOn, forKey: "calendar"); askCalendar(); follow() } }
    private static func saved(_ key: String, _ standard: Bool) -> Bool { UserDefaults.standard.register(defaults: [key: standard]); return UserDefaults.standard.bool(forKey: key) }
    @Published var city = UserDefaults.standard.data(forKey: "city").flatMap { try? JSONDecoder().decode(City.self, from: $0) } { didSet { UserDefaults.standard.set(try? JSONEncoder().encode(city), forKey: "city"); follow() } }
    @Published var state = KeyboardState.resting
    @Published var track: Track?
    @Published var enabled = saved("enabled", true) { didSet { UserDefaults.standard.set(enabled, forKey: "enabled"); sync { $0.enabled = self.enabled }; follow() } }
    private struct Shared { var show = Inputs(), enabled = true, retry = false, quit = false, asleep = false }
    private var shared = Shared(), reader: NowPlayingReader?, forecast: WeatherReader?, calendar: EventReader?; private let guardLock = NSLock(), done = DispatchSemaphore(value: 0), still = DispatchSemaphore(value: 0)
    private func sync<T>(_ f: (inout Shared) -> T) -> T { guardLock.lock(); defer { guardLock.unlock() }; return f(&shared) }

    private static let log = Logger(subsystem: "local.hud.keyboard", category: "state")      // no song names in the log
    init() {
        let on = enabled; sync { $0.enabled = on }; let t0 = FocusPlan.list(UserDefaults.standard.data(forKey: "timer"))[0]; timer = timers.contains(t0) ? t0 : timers[0]
        reader = NowPlayingReader(folder: Bundle.main.resourceURL!) { t in self.sync { $0.show.track = t }; DispatchQueue.main.async { self.track = t } }
        forecast = WeatherReader { w, failed in                 // after a failure the last weather stays until it is too old
            if !failed { self.sync { $0.show.sky = w } }; DispatchQueue.main.async { if !failed { self.sky = w }; self.skyFailed = failed }
        }
        calendar = EventReader { e in self.sync { $0.show.events = e } }
        if sets.isEmpty { sets = [FaceSet(name: "Set 1", faces: Self.saved("weather", true) ? ["weather"] : [])] }      // from before there were faces
        if !sets.contains(where: { $0.id == setID }) { setID = sets[0].id }
        FaceArt.shared.loaded = { DispatchQueue.main.async { self.gallery.version += 1 } }
        askCalendar(); follow()
        // The Mac waits for this before it sleeps: the screen is given back first, and nothing is sent until the Mac is awake again.
        let c = NSWorkspace.shared.notificationCenter
        c.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: nil) { _ in self.sync { $0.asleep = true }; _ = self.still.wait(timeout: .now() + 6) }
        c.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { _ in self.sync { $0.asleep = false } }
        let t = Thread { self.run() }; t.qualityOfService = .userInitiated; t.start()
    }
    /// Nobody is asked about the weather or the calendar while they are not wanted.
    private func follow() {
        let r = rainOn, s = songOn, f = chosen.faces.compactMap(face), e = chosen.every; sync { $0.show.rainOn = r; $0.show.songOn = s; $0.show.faces = f; $0.show.every = e }
        forecast?.follow(enabled && (r || needsWeather) ? city : nil); calendar?.follow(enabled && calendarOn)
    }
    var chosen: FaceSet {
        get { sets.first { $0.id == setID } ?? sets.first ?? FaceSet(name: "", faces: []) }
        set { if let i = sets.firstIndex(where: { $0.id == newValue.id }) { sets[i] = newValue } }
    }
    func face(_ id: String) -> Face? { id == "weather" ? .weather : id == "clock" ? .clock : own.first { $0.id == id }.map { .custom($0) } }
    var needsWeather: Bool { chosen.faces.compactMap(face).contains { if case .custom(let c) = $0 { return c.extras.contains { $0.kind == .weather } }; return $0 == .weather } }
    /// Puts a face into the set, at the end, or takes it out.
    func toggle(_ id: String) {
        if id == "weather", city == nil, !chosen.faces.contains(id) { tab = .settings; search.start() }
        if let i = chosen.faces.firstIndex(of: id) { chosen.faces.remove(at: i) } else { chosen.faces.append(id) }
    }
    func addSet() { let n = (1...99).first { n in !sets.contains { $0.name == "Set \(n)" } } ?? 0, s = FaceSet(name: "Set \(n)", faces: ["clock"]); sets.append(s); setID = s.id }
    func removeSet() { guard sets.count > 1 else { return }; let id = setID; setID = sets.first { $0.id != id }!.id; sets.removeAll { $0.id == id } }
    /// Copies a photo or GIF into the app, puts it into the set and opens it for editing.
    func addFace(_ url: URL, done: @escaping (Bool) -> Void = { _ in }) {
        faceNote = "Reading the picture…"
        DispatchQueue.global(qos: .userInitiated).async { let r = Result { try FaceFiles.add(url) }; DispatchQueue.main.async {
            switch r {
            case .success(let f): self.faceNote = nil; self.own.append(f); self.chosen.faces.append(f.id); self.tab = .faces; self.edit(f.id); done(true)
            case .failure(let e): self.faceNote = (e as? Failure)?.text ?? "The picture could not be copied."; done(false)
            }
        } }
    }
    func removeFace(_ f: CustomFace) { if editing == f.id { edit(nil) }; for i in sets.indices { sets[i].faces.removeAll { $0 == f.id } }; own.removeAll { $0.id == f.id }; FaceFiles.remove(f) }
    func edit(_ id: String?) { editing = id; preview.kind = id.map { .face($0) } ?? .live }
    private func askCalendar() {
        guard calendarOn, !EventReader.allowed else { return }
        NSApp?.activate(ignoringOtherApps: true); calendar?.ask { ok in self.calendarRefused = !ok; if ok { self.follow() } else { self.calendarOn = false } }
    }
    func focus(_ start: Bool) { sync { $0.show.focus = start ? self.timer.begin(Date().timeIntervalSince1970) : nil } }
    func add(_ p: FocusPlan) {
        guard p.valid else { return }
        if !timers.contains(p) { guard timers.count < FocusPlan.most else { return }; timers = (timers + [p]).sorted { ($0.work, $0.rest) < ($1.work, $1.rest) } }; timer = p
    }
    func remove(_ p: FocusPlan) { guard timers.count > 1 else { return }; timers.removeAll { $0 == p }; if timer == p { timer = timers[0] } }
    private func run() {
        let keyboard = KeyboardScreen(connect: { try openKeyboard() }), director = Director(icons: Self.icons); var awake: NSObjectProtocol?, known = KeyboardState.resting, before = Director.Shown.nothing, line: String?, last: Picture?
        var turn = 0, vendor = false, asleep = false, paused: UInt64 = 0      // `began` does not count while the Mac sleeps
        while true {
            let began = DispatchTime.now().uptimeNanoseconds
            if turn % 20 == 0 { vendor = vendorSoftware() != nil }; turn += 1       // never draw while it may be sending a picture
            let s = sync { s in defer { s.retry = false }; return s }, now = Date().timeIntervalSince1970
            if s.quit { break }
            if s.retry { keyboard.retry() }
            autoreleasepool {
                let draw = s.enabled && !vendor, p = draw && !s.asleep ? director.picture(s.show, now: now) : nil; keyboard.update(p, now: now, asleep: s.asleep)
                if s.asleep != asleep { asleep = s.asleep; paused = began; Self.log.notice("the Mac \(asleep ? "goes to sleep" : "is awake", privacy: .public)"); if asleep { while still.wait(timeout: .now()) == .success {}; still.signal() } }
                // Awake for a while with the display on, but nobody said so: do not stay dark for good.
                if asleep, began - paused > 30_000_000_000, CGDisplayIsAsleep(CGMainDisplayID()) == 0 { sync { $0.asleep = false } }
                if p != last { last = p; let i = p?.fine; DispatchQueue.main.async { self.preview.live = i } }
                let what = draw ? director.shown : .nothing; if what != before { before = what; DispatchQueue.main.async { self.shown = what } }
            }
            var text: String?
            if let f = s.show.focus {
                switch f.phase(now) { case .work: text = "Focus until \(timeText(f.end(now)))"; case .rest: text = "Break until \(timeText(f.end(now)))"; case .over: sync { if $0.show.focus == f { $0.show.focus = nil } } }
            }
            if text != line { line = text; DispatchQueue.main.async { self.focusLine = text } }
            if keyboard.state != known {
                known = keyboard.state; let k = known; DispatchQueue.main.async { self.state = k }; Self.log.notice("keyboard: \(String(describing: k), privacy: .public)"); if case .stopped = k { Self.log.notice("\(keyboard.note, privacy: .public)") }
                if k == .showing, awake == nil { awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Drawing on the keyboard") }
                if k != .showing, let a = awake { ProcessInfo.processInfo.endActivity(a); awake = nil }
            }
            usleep(UInt32(max(10_000, 100_000 - Int((DispatchTime.now().uptimeNanoseconds - began) / 1000))))      // sending took its time already; a scrolling title needs it
        }
        keyboard.rest(); done.signal()
    }
    func retry() { sync { $0.retry = true } }
    func shutDown() { reader?.stop(); sync { $0.quit = true }; _ = done.wait(timeout: .now() + 5) }   // gives the screen back first

    var line: String {
        guard enabled else { return "Off" }
        switch state {
        case .resting: return "Nothing to show"
        case .showing: return "Showing on the keyboard"
        case .waiting(let t), .stopped(let t): return t.components(separatedBy: ". ").first!.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
    }
    /// What exactly is on the screen, or what to do about a problem.
    var detail: String? {
        guard enabled else { return "The keyboard shows its own picture" }
        if case .stopped(let t) = state { return t }
        guard state == .showing else { return nil }
        switch shown {
        case .song: return track.map { [$0.title, $0.artist].filter { !$0.isEmpty }.joined(separator: " – ") }
        case .weather: return sky.map { "\($0.city), \(degrees($0.temperature))" }
        case .clock: return "Clock"
        case .custom: return "Your own face"
        case .event: return "Your next event"
        case .rain: return "Rain warning"
        case .focus: return focusLine
        case .over: return "The focus timer has ended"
        case .nothing: return nil
        }
    }
}
