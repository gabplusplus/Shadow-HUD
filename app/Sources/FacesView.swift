// The Faces tab: face sets, the default faces, and the editor for own photos and GIFs.
import SwiftUI
import UniformTypeIdentifiers

struct FacesView: View {
    @ObservedObject var hud: HUD
    @ObservedObject var gallery: Gallery
    @State private var naming = false
    init(_ h: HUD) { hud = h; gallery = h.gallery }

    var body: some View {
        if let id = hud.editing, let i = hud.own.firstIndex(where: { $0.id == id }) { FaceEditor(hud: hud, face: Binding(get: { i < hud.own.count ? hud.own[i] : CustomFace(name: "", file: "") }, set: { if i < hud.own.count, hud.own[i].id == $0.id { hud.own[i] = $0 } })) }
        else { VStack(alignment: .leading, spacing: 10) { sets; faces } }
    }
    private var sets: some View {
        Card {
            HStack { Title("Face Set"); Spacer(); Menu { Button("Rename") { naming.toggle() }; Button("Remove") { hud.removeSet() }.disabled(hud.sets.count < 2) } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize().accessibilityLabel("Rename or remove the set") }
            GlassEffectContainer(spacing: 2) { LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(hud.sets) { s in Choice(s.name, s.id == hud.setID, .capsule, { hud.setID = s.id; naming = false }) { Text(s.name).font(.system(size: 11, weight: .medium)).lineLimit(1).padding(.horizontal, 6).frame(maxWidth: .infinity).frame(height: 24) } }
                if hud.sets.count < 8 { Choice("Add a set", false, .capsule, { hud.addSet() }) { Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(maxWidth: .infinity).frame(height: 24) } }
            } }
            if naming { HStack { GlassField("Name", "Name of the set", Binding(get: { hud.chosen.name }, set: { hud.chosen.name = String($0.prefix(16)) })).onSubmit { naming = false }; Button("Done") { naming = false } } }
            if hud.chosen.faces.count > 1 {
                HStack { Text("Switch every").font(.system(size: 12)); Spacer()
                    Picker("Switch every", selection: Binding(get: { hud.chosen.every }, set: { hud.chosen.every = $0 })) { ForEach(FaceSet.times, id: \.self) { Text($0 < 60 ? "\(Int($0)) seconds" : $0 == 60 ? "minute" : $0 < 3600 ? "\(Int($0 / 60)) minutes" : "hour").tag($0) } }.pickerStyle(.menu).fixedSize() }
            } else { Note(hud.chosen.faces.isEmpty ? "No face chosen: the keyboard shows its own picture." : "One face stays on. Choose more and they take turns.") }
        }
    }
    private var faces: some View {
        Card {
            HStack { Title("Default Faces"); Spacer(); Button("Add Photo or GIF", systemImage: "plus") { Self.pick(hud) }.disabled(hud.own.count >= 24) }
            Note("Shown when nothing else is going on. Click to choose.")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 10) {
                tile(.weather, "Weather"); tile(.clock, "Clock"); ForEach(hud.own) { tile(.custom($0), $0.name) }
            }
            if let n = hud.faceNote { Note(n) }
        }
    }
    private func tile(_ f: Face, _ name: String) -> some View {
        let n = hud.chosen.faces.firstIndex(of: f.id), mine: CustomFace? = { if case .custom(let c) = f { return c }; return nil }()
        return VStack(spacing: 4) {
            Button { hud.toggle(f.id) } label: {
                Group { if let i = hud.preview.small(f, hud) { Image(decorative: i, scale: 2).resizable().interpolation(.high) } else { Color.black.overlay { Image(systemName: "photo").foregroundStyle(.secondary) } } }
                    .frame(width: 60, height: 100).clipShape(.rect(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(n == nil ? Color.white.opacity(0.15) : .accentColor, lineWidth: n == nil ? 1 : 2.5)).contentShape(.rect(cornerRadius: 10))
            }.buttonStyle(.plain).help(name).accessibilityLabel(name).accessibilityAddTraits(n == nil ? [] : .isSelected)
                .overlay(alignment: .topTrailing) { if let n { Group { if hud.chosen.faces.count > 1 { Text("\(n + 1)") } else { Image(systemName: "checkmark") } }.font(.system(size: 9, weight: .bold)).foregroundStyle(.white).frame(width: 17, height: 17).background(Color.accentColor, in: .circle).padding(5).allowsHitTesting(false) } }
                .overlay(alignment: .bottomTrailing) { if let c = mine { Choice("Edit \(name)", false, .circle, { hud.edit(c.id) }) { Image(systemName: "pencil").font(.system(size: 10, weight: .semibold)).frame(width: 20, height: 20) }.padding(4) } }
                .contextMenu { if let c = mine { Button("Edit") { hud.edit(c.id) }; Button("Remove") { hud.removeFace(c) } } }
            Text(name).font(.system(size: 10)).lineLimit(1).truncationMode(.middle).frame(width: 64)
        }
    }
    /// The panel closes when the file dialog opens, so the settings come back in their window.
    static func pick(_ hud: HUD) {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image]; p.allowsMultipleSelection = false; p.message = "Choose a photo or GIF for a new face"; p.prompt = "Add Face"; NSApp.activate(ignoringOtherApps: true)
        p.begin { r in guard r == .OK, let u = p.url else { return }; hud.addFace(u); Delegate.shared?.showWindow() }
    }
}

struct FaceEditor: View {
    @ObservedObject var hud: HUD
    @Binding var face: CustomFace

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Choice("Back to all faces", false, .circle, { hud.edit(nil) }) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold)).frame(width: 24, height: 24) }
                GlassField("Name", "Name of the face", Binding(get: { face.name }, set: { face.name = String($0.prefix(24)) }))
                Choice("Remove this face", false, .circle, { hud.removeFace(face) }) { Image(systemName: "trash").font(.system(size: 11, weight: .medium)).foregroundStyle(.red).frame(width: 24, height: 24) }
            }
            Card {
                Title(face.moves ? "GIF" : "Photo")
                Choices(all: [(true, "Fill the screen"), (false, "Show all of it")], pick: $face.fill)
                if face.fill { HStack(spacing: 8) { Text("Position").font(.system(size: 12)); Slider(value: $face.shift, in: 0...1).accessibilityLabel("Position of the picture") } }
                if face.moves {
                    Choices(all: [(.smooth, "Smooth"), (.balanced, "Balanced"), (.calm, "Calm")], pick: $face.motion)
                    Note(face.motion == .smooth ? "6 steps a second, with simpler colors." : face.motion == .balanced ? "3 to 6 steps a second, with better colors." : "1 step a second, with the best colors.")
                    Note("The key lights flicker faintly while a GIF plays.")
                }
            }
            Card { Title("Complications"); ForEach(Complication.Kind.allCases, id: \.self) { extra($0) } }
        }
    }
    private func extra(_ k: Complication.Kind) -> some View {
        let i = face.extras.firstIndex { $0.kind == k }, (symbol, color, name) = k == .time ? ("clock.fill", Color.orange, "Time") : k == .date ? ("calendar", .red, "Date") : ("thermometer.medium", .cyan, "Temperature")
        return VStack(alignment: .leading, spacing: 8) {
            Row(symbol, color, name, k == .weather && hud.city == nil ? "Needs a city, see Settings" : nil) { Toggle(name, isOn: Binding(get: { i != nil }, set: { on in if on { face.extras.append(Complication(kind: k, spot: k == .weather ? 0 : 7, large: k == .time)) } else { face.extras.removeAll { $0.kind == k } } })) }
            if let i { HStack(spacing: 12) { Choices(all: [(false, "Small"), (true, "Large")], pick: Binding(get: { i < face.extras.count && face.extras[i].large }, set: { if i < face.extras.count { face.extras[i].large = $0 } })).frame(width: 130); Spacer(); spots(i, name) }.padding(.leading, 33) }
        }
    }
    /// Nine places, laid out like the screen.
    private func spots(_ i: Int, _ name: String) -> some View {
        let places = ["top left", "top", "top right", "left", "middle", "right", "bottom left", "bottom", "bottom right"]
        return VStack(spacing: 3) { ForEach(0..<3, id: \.self) { y in HStack(spacing: 3) { ForEach(0..<3, id: \.self) { x in
            let s = y * 3 + x, on = i < face.extras.count && face.extras[i].spot == s
            Button { if i < face.extras.count { face.extras[i].spot = s } } label: { RoundedRectangle(cornerRadius: 4).fill(on ? Color.accentColor : Color.primary.opacity(0.14)).frame(width: 22, height: 14).contentShape(.rect) }.buttonStyle(.plain).help(places[s].capitalized).accessibilityLabel("\(name) \(places[s])").accessibilityAddTraits(on ? .isSelected : [])
        } } } }.padding(5).glassEffect(.regular, in: .rect(cornerRadius: 9))
    }
}
