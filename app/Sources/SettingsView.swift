// The settings panel under the menu bar symbol: on the left what is going on now, on the right the tabs.
// Liquid Glass is for its controls only: the keyboard's screen and its preview have none.
import SwiftUI
import ServiceManagement

/// Finds the city for the weather. The Mac's own location is never used.
final class CitySearch: ObservableObject {
    @Published var open = false
    @Published var name = ""
    @Published var found = [City]()
    @Published var note = ""
    private var turn = 0
    func start() { open = true; name = ""; found = []; note = "" }
    func stop() { open = false; turn += 1 }
    func go() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines); found = []; guard n.count > 1 else { note = "Type at least two letters."; return }
        turn += 1; let mine = turn; note = "Searching…"
        WeatherReader.search(n) { r in DispatchQueue.main.async {
            guard mine == self.turn else { return }
            guard let r else { self.note = "The weather service could not be reached. Try again in a moment."; return }
            self.found = r; self.note = r.isEmpty ? "No city with this name was found." : ""
        } }
    }
}

/// A new focus timer being typed in.
final class TimerEditor: ObservableObject {
    @Published var open = false
    @Published var work = "" { didSet { let c = Self.clean(work); if c != work { work = c } } }
    @Published var rest = "" { didSet { let c = Self.clean(rest); if c != rest { rest = c } } }
    private static func clean(_ s: String) -> String { String(s.filter { "0"..."9" ~= $0 }.prefix(3)) }
    func start(_ p: FocusPlan) { work = "\(p.work)"; rest = "\(p.rest)"; open = true }
    var plan: FocusPlan? { let p = FocusPlan(work: Int(work) ?? 0, rest: Int(rest) ?? 0); return p.valid ? p : nil }
    func step(_ way: ReferenceWritableKeyPath<TimerEditor, String>, _ by: Int, _ range: ClosedRange<Int>) {      // to the next multiple of 5
        let n = Int(self[keyPath: way]) ?? 0, m = by > 0 ? (n / 5 + 1) * 5 : ((n + 4) / 5 - 1) * 5; self[keyPath: way] = "\(min(max(m, range.lowerBound), range.upperBound))"
    }
}

struct SettingsView: View {
    @ObservedObject var hud: HUD
    init(_ h: HUD) { hud = h }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 10) { PreviewView(hud); now; focus }.frame(width: 172)
            VStack(spacing: 10) {
                HStack(spacing: 6) {
                    GlassEffectContainer(spacing: 2) { HStack(spacing: 6) { tab(.faces, "Faces", "person.crop.rectangle.stack"); tab(.activities, "Activities", "bolt.fill"); tab(.settings, "Settings", "gearshape") } }
                    Choice("Quit Keyboard HUD", false, .circle, { NSApp.terminate(nil) }) { Image(systemName: "power").font(.system(size: 12, weight: .semibold)).frame(width: 28, height: 28) }.keyboardShortcut("q")
                }
                ScrollView { Group { switch hud.tab { case .faces: FacesView(hud); case .activities: ActivitiesView(hud); case .settings: GeneralView(hud) } }.padding(.horizontal, 6).padding(.vertical, 2) }.scrollBounceBehavior(.basedOnSize).padding(.horizontal, -6)
            }.frame(width: 312, height: 452)
        }.buttonStyle(.glass).buttonBorderShape(.capsule).toggleStyle(.switch).controlSize(.small).labelsHidden().padding(14).fixedSize()
    }
    private func tab(_ t: HUD.Tab, _ name: String, _ symbol: String) -> some View {
        Choice(name, hud.tab == t, .capsule, { hud.tab = t; hud.edit(nil) }) { Label(name, systemImage: symbol).font(.system(size: 11.5, weight: .medium)).labelStyle(.titleAndIcon).frame(maxWidth: .infinity).frame(height: 28) } }

    private var now: some View {
        Card {
            HStack { Title("On Keyboard"); Spacer(); Toggle("Show on keyboard", isOn: $hud.enabled) }
            VStack(alignment: .leading, spacing: 2) { Note(hud.line); if let d = hud.detail { Note(d).lineLimit(3) } }
            if case .stopped = hud.state { Button("Try Again") { hud.retry() } }
        }
    }
    private var focus: some View {
        Card { HStack { VStack(alignment: .leading, spacing: 2) { Title("Focus Timer"); Note(hud.focusLine ?? hud.timer.short + " min") }; Spacer(minLength: 2)
            Button(hud.focusLine == nil ? "Start" : "Stop") { hud.focus(hud.focusLine == nil) }.buttonStyle(.glassProminent).tint(hud.focusLine == nil ? .orange : .red).disabled(!hud.enabled) } }
    }
}

struct PreviewView: View {
    @ObservedObject var hud: HUD
    @ObservedObject var preview: Preview
    @ObservedObject var gallery: Gallery
    init(_ h: HUD) { hud = h; preview = h.preview; gallery = h.gallery }
    private var moves: Bool { if case .face(let id) = preview.kind { return hud.own.first { $0.id == id }?.moves == true }; return false }
    /// 1.5 points for each of the keyboard's pixels: three dots on a Retina screen, exactly as many as the picture has.
    var body: some View {
        VStack(spacing: 7) {
            TimelineView(.periodic(from: .now, by: moves ? 0.17 : 30)) { _ in
                if let i = preview.picture(hud) { Image(decorative: i, scale: 2).resizable() }
                else { Text(preview.kind == .live ? "The keyboard shows\nits own picture" : "Reading the picture…").font(.caption).multilineTextAlignment(.center).foregroundStyle(Color(white: 0.7)).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black) }
            }.frame(width: 144, height: 240).clipShape(.rect(cornerRadius: 10)).padding(9)
                .background(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.1)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 19)).overlay(RoundedRectangle(cornerRadius: 19).strokeBorder(.white.opacity(0.12)))
            HStack(spacing: 6) { Text(preview.name(hud)).font(.caption).foregroundStyle(.secondary).lineLimit(1); if preview.kind != .live && hud.editing == nil { Button("Live") { preview.kind = .live } } }.frame(height: 20)
        }
    }
}

/// Faces that appear by themselves, in the order in which they win.
struct ActivitiesView: View {
    @ObservedObject var hud: HUD
    @ObservedObject var preview: Preview.Eye
    @ObservedObject var editor: TimerEditor
    init(_ h: HUD) { hud = h; preview = h.preview.eye; editor = h.editor }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Note("These faces appear by themselves and cover your default faces. The upper one wins.").padding(.horizontal, 4)
            Card {
                Row("timer", .orange, "Focus Timer", hud.focusLine ?? hud.timer.text) { eye(.focus) }
                timers.disabled(hud.focusLine != nil).opacity(hud.focusLine == nil ? 1 : 0.5)
                if editor.open && hud.focusLine == nil { newTimer }
            }
            Card { Row("music.note", .pink, "Now Playing", "Cover, title and time") { HStack(spacing: 10) { eye(.song); Toggle("Now playing", isOn: $hud.songOn) } } }
            Card {
                Row("calendar", .red, "Next Event", "From 15 min before") { HStack(spacing: 10) { eye(.event); Toggle("Next event", isOn: $hud.calendarOn) } }
                if hud.calendarRefused { Note("Allow it in System Settings > Privacy & Security > Calendars.") }
            }
            Card { Row("cloud.rain.fill", .indigo, "Rain Warning", hud.city == nil ? "Needs a city, see Settings" : "Up to 30 minutes ahead") { HStack(spacing: 10) { eye(.rain); Toggle("Rain warning", isOn: $hud.rainOn).disabled(hud.city == nil) } } }
        }
    }
    private func eye(_ k: Preview.Kind) -> some View { Choice("Preview this face", preview.kind == k, .circle, { hud.preview.kind = preview.kind == k ? .live : k }) { Image(systemName: "eye").font(.system(size: 10, weight: .semibold)).frame(width: 22, height: 22) } }
    private var timers: some View {
        GlassEffectContainer(spacing: 2) { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
            ForEach(hud.timers, id: \.self) { p in
                Choice(p.text, hud.timer == p, .capsule, color: .orange, { hud.timer = p; if editor.open { editor.start(p) } }) { Text(p.short).font(.system(size: 11, weight: .medium)).monospacedDigit().frame(maxWidth: .infinity).frame(height: 24) }
                    .contextMenu { Button("Remove") { hud.remove(p) }.disabled(hud.timers.count < 2) }
            }
            Choice(editor.open ? "Cancel" : "Add a timer", false, .capsule, { if editor.open { editor.open = false } else { editor.start(hud.timer) } }) { Image(systemName: editor.open ? "xmark" : "plus").font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 24) }
        } }
    }
    private var newTimer: some View {
        VStack(alignment: .leading, spacing: 8) {
            minutes("Focus", \.work, FocusPlan.works); minutes("Break", \.rest, FocusPlan.rests)
            if editor.plan == nil { Note("Focus can be 1 to 180 minutes, a break 0 to 60.") }
            HStack {
                Button("Remove \(hud.timer.short)") { hud.remove(hud.timer); editor.start(hud.timer) }.disabled(hud.timers.count < 2); Spacer()
                Button("Add Timer") { if let p = editor.plan { hud.add(p); editor.open = false } }.buttonStyle(.glassProminent).tint(.orange)
                    .disabled(editor.plan.map { hud.timers.contains($0) || hud.timers.count >= FocusPlan.most } ?? true)
            }
        }
    }
    private func minutes(_ name: String, _ path: ReferenceWritableKeyPath<TimerEditor, String>, _ range: ClosedRange<Int>) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 12)); Spacer()
            Button { editor.step(path, -5, range) } label: { Image(systemName: "minus").frame(width: 10, height: 12) }.accessibilityLabel("Less \(name)")
            GlassField(name, "0", Binding(get: { editor[keyPath: path] }, set: { editor[keyPath: path] = $0 })).multilineTextAlignment(.center).monospacedDigit().frame(width: 48)
            Button { editor.step(path, 5, range) } label: { Image(systemName: "plus").frame(width: 10, height: 12) }.accessibilityLabel("More \(name)")
            Text("min").font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}

struct GeneralView: View {
    @ObservedObject var hud: HUD
    @ObservedObject var search: CitySearch
    @State private var atLogin = false
    init(_ h: HUD) { hud = h; search = h.search }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Card {
                Row("mappin.and.ellipse", .green, "City", hud.city?.full ?? "For the weather and rain") { Button(search.open ? "Cancel" : hud.city == nil ? "Choose" : "Change") { if search.open { search.stop() } else { search.start() } } }
                if search.open { cities }
                if hud.skyFailed && (hud.rainOn || hud.needsWeather) { Note("The weather service can't be reached right now.") }
            }
            Card {
                Title("Menu Bar Symbol")
                GlassEffectContainer(spacing: 2) { HStack(spacing: 6) { ForEach(MenuSymbol.allCases, id: \.self) { s in Choice(s.name, hud.symbol == s, .rect(cornerRadius: 9), { hud.symbol = s }) { Image(nsImage: s.image(on: true)).frame(maxWidth: .infinity).frame(height: 28) } } } }
            }
            Card { Row("power", .gray, "Open at Login", nil) { Toggle("Open at login", isOn: Binding(get: { atLogin }, set: login)) } }
            Note("Weather by Open-Meteo").padding(.horizontal, 4)
        }.onAppear { DispatchQueue.global().async { let on = SMAppService.mainApp.status == .enabled; DispatchQueue.main.async { atLogin = on } } }      // slow to answer
    }
    private var cities: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { GlassField("City", "City name", $search.name).onSubmit { search.go() }; Button("Search") { search.go() } }
            Note(search.note.isEmpty ? "The name is sent to open-meteo.com, a free weather service." : search.note)
            GlassEffectContainer(spacing: 2) { VStack(spacing: 5) { ForEach(Array(search.found.prefix(6).enumerated()), id: \.offset) { _, c in
                Choice(c.full, false, .capsule, { hud.city = c; search.stop() }) { Text(c.full).font(.system(size: 11)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4).padding(.horizontal, 10) }
            } } }
        }
    }
    private func login(_ on: Bool) {
        do { if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { NSSound.beep() }
        atLogin = SMAppService.mainApp.status == .enabled
    }
}
