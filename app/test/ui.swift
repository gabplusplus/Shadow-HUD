// Opens the settings, without a keyboard and with settings of its own, uses them and saves pictures of them. It uses the window, which has
// the same content as the panel under the symbol: macOS often ignores a scripted click on the symbol, so try that one by hand.
import ImageIO
import SwiftUI

func openKeyboard() throws -> Link { throw Failure("No keyboard in this test", waiting: true) }

enum UITest {
    private static let folder = ProcessInfo.processInfo.environment["HUD_UI"]!; private static var bad = 0, awake: NSObjectProtocol?
    private static func ok(_ n: String, _ v: Bool) { print(v ? "ok   " : "FAIL ", n); if !v { bad += 1 } }
    private static func save(_ w: NSWindow?, _ n: String) {
        // Glass is drawn by the system, so take the window as it is on the screen; an app may do that with its own windows.
        typealias Take = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let w, let f = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), let i = unsafeBitCast(f, to: Take.self)(.null, 8, UInt32(w.windowNumber), 1 | 8)?.takeRetainedValue() {
            try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(n).png")); return }
        print("note  the system gave no picture of the window, so glass is missing in \(n)")
        guard let v = w?.contentView, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { ok("a picture of \(n)", false); return }
        v.cacheDisplay(in: v.bounds, to: r); let i = NSImage(size: v.bounds.size); i.addRepresentation(r)
        let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: r.pixelsWide, pixelsHigh: r.pixelsHigh, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!; out.size = v.bounds.size
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out); v.effectiveAppearance.performAsCurrentDrawingAppearance { NSColor.windowBackgroundColor.setFill(); NSRect(origin: .zero, size: v.bounds.size).fill() }; i.draw(in: NSRect(origin: .zero, size: v.bounds.size)); NSGraphicsContext.restoreGraphicsState()
        try? out.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(n).png"))
    }
    private static func find<T: NSView>(_ v: NSView?, _ t: T.Type) -> T? { guard let v else { return nil }; if let x = v as? T { return x }; for s in v.subviews { if let x = find(s, t) { return x } }; return nil }
    static func start(_ d: Delegate) {
        setvbuf(stdout, nil, _IOLBF, 0); awake = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Test")      // else macOS delays the steps
        let hud = Delegate.hud!; hud.songOn = false /* the Mac may be playing one */; hud.city = City(name: "Paris", region: "France", latitude: 48.85, longitude: 2.35)
        var beat = Date(), worst = 0.0, calm = 0.0, when = 0.0; let begun = Date()                     // how long the panel ever stands still
        let pulse = Timer(timeInterval: 0.02, repeats: true) { _ in let d = Date().timeIntervalSince(beat); if d > worst { worst = d; when = Date().timeIntervalSince(begun) }; beat = Date() }; RunLoop.main.add(pulse, forMode: .common)
        func panel() -> NSWindow? { NSApp.windows.first { $0.title == "Keyboard HUD" && $0.isVisible && $0.styleMask.contains(.titled) } }
        FaceFiles.folder = URL(fileURLWithPath: folder).appendingPathComponent("Faces-\(getpid())"); var first: CGImage?
        /// An evening sky, or with more frames a ball that bounces in it.
        func file(_ name: String, _ type: String, _ n: Int) -> URL {
            let u = URL(fileURLWithPath: folder).appendingPathComponent(name), d = CGImageDestinationCreateWithURL(u as CFURL, type as CFString, n, nil)!
            for i in 0..<n { let c = CGContext(data: nil, width: 480, height: 360, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; gradient(c, [0x17324D, 0x2E5E7E, 0xF2A65A], end: 360)
                c.setFillColor(rgb(0xFFF1C9)); c.fillEllipse(in: CGRect(x: 190, y: 90 + 150 * abs(sin(Double(i) / Double(n) * .pi)), width: 90, height: 90)); CGImageDestinationAddImage(d, c.makeImage()!, n > 1 ? [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.08]] as CFDictionary : nil) }
            CGImageDestinationFinalize(d); return u }
        var steps = [(Double, () -> Void)](); func after(_ s: Double, _ f: @escaping () -> Void) { steps.append((s, f)) }
        /// Opens the window again if needed.
        func shot(_ n: String, _ tries: Int = 6) { if let w = panel() { save(w, n) } else if tries == 0 { ok("the window opens for \(n)", false) } else { d.showWindow(); steps.insert((0.6, { shot(n, tries - 1) }), at: 0) } }
        func next() { guard !steps.isEmpty else { return }; let (s, f) = steps.removeFirst(); DispatchQueue.main.asyncAfter(deadline: .now() + s) { f(); next() } }      // one by one: long timers may be late
        after(3) { let b = NSApp.windows.lazy.compactMap { find($0.contentView, NSStatusBarButton.self) }.first; ok("the symbol is in the menu bar", b?.image != nil); d.showWindow() }
        after(1.5) { let t = Date(), c = NSWorkspace.shared.notificationCenter; c.post(name: NSWorkspace.willSleepNotification, object: nil); ok("the Mac may sleep as soon as drawing has stopped", Date().timeIntervalSince(t) < 1.5) }
        after(0.3) { ok("asleep, nothing is drawn", hud.preview.live == nil); NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didWakeNotification, object: nil) }
        after(0.5) { ok("awake, it goes on", hud.preview.live != nil) }
        after(1.5) { ok("the weather is there", hud.sky?.city == "Paris"); ok("the live preview has a picture", hud.preview.live != nil); ok("the weather is the first set", hud.sets.count == 1 && hud.chosen.faces == ["weather"] && hud.shown == .weather); shot("faces") }
        // A photo and a GIF
        after(0.2) { hud.toggle("clock"); hud.addFace(file("Evening.jpg", "public.jpeg", 1)) }
        after(1) { ok("a photo is added, chosen and opened", hud.own.count == 1 && hud.chosen.faces == ["weather", "clock", hud.own[0].id] && hud.editing == hud.own[0].id && hud.preview.picture(hud) != nil)
            hud.own[0].extras = [Complication(kind: .time, spot: 7, large: true), Complication(kind: .date, spot: 7, large: false)] }
        after(0.5) { shot("photo") }
        after(0.1) { hud.addFace(file("Bouncing ball.gif", "com.compuserve.gif", 20)) }
        after(1) { ok("a GIF is added and known as one", hud.own.count == 2 && hud.own[1].moves); hud.own[1].extras = [Complication(kind: .weather, spot: 0, large: true)]; shot("gif") }
        after(0.1) { hud.edit(nil); hud.chosen.faces = [hud.own[1].id] }
        after(0.7) { first = hud.preview.live }
        after(0.8) { ok("the GIF plays", hud.shown == .custom && first != nil && hud.preview.live !== first); hud.toggle("weather"); hud.toggle(hud.own[0].id); shot("set") }
        after(0.1) { hud.addSet(); ok("a second set starts with the clock", hud.sets.map(\.name) == ["Set 1", "Set 2"] && hud.chosen.faces == ["clock"]) }
        after(0.6) { ok("and is shown", hud.shown == .clock); hud.removeSet(); ok("removing it brings back the first", hud.sets.count == 1 && hud.chosen.faces.count == 3) }
        after(0.1) { let f = hud.own[0]; hud.removeFace(f); ok("a removed face leaves the set and the disk", hud.own.count == 1 && hud.chosen.faces.count == 2 && !FileManager.default.fileExists(atPath: FaceFiles.folder.appendingPathComponent(f.file).path)) }
        after(0.1) { calm = worst; FacesView.pick(hud) }
        after(1.5) { let p = NSApp.windows.compactMap { $0 as? NSOpenPanel }.first { $0.isVisible }; ok("the button opens the file dialog", p != nil); p?.cancel(nil); worst = calm; beat = Date() }      // the system takes its time for this dialog
        after(0.3) { ok("canceling it changes nothing", hud.own.count == 1 && hud.faceNote == nil); hud.addFace(URL(fileURLWithPath: "/etc/hosts")) }
        after(0.5) { ok("another file is refused with a reason", hud.own.count == 1 && hud.faceNote?.contains("not a picture") == true); ok("faces and sets are kept", (UserDefaults.standard.data(forKey: "faces").flatMap { try? JSONDecoder().decode([CustomFace].self, from: $0) }) == hud.own && (UserDefaults.standard.data(forKey: "sets").flatMap { try? JSONDecoder().decode([FaceSet].self, from: $0) }) == hud.sets); hud.faceNote = nil; hud.chosen.faces = ["weather"]; hud.tab = .activities }
        for k in [Preview.Kind.song, .event, .rain, .focus] { after(0.3) { hud.preview.kind = k }; after(0.4) { ok("sample \(k)", hud.preview.picture(hud) != nil); shot("\(k)") } }
        after(0.3) { hud.preview.kind = .focus; hud.editor.start(hud.timer); hud.editor.work = "9a0"; hud.editor.step(\.rest, 5, FocusPlan.rests); hud.editor.step(\.rest, 5, FocusPlan.rests) }
        after(0.5) { ok("a new timer is typed in", hud.editor.plan == FocusPlan(work: 90, rest: 15)); shot("timer") }
        after(0.1) { hud.add(hud.editor.plan!); hud.editor.open = false }
        after(0.5) { ok("and added, chosen and kept", hud.timer.short == "90 / 15" && hud.timers.count == 3 && FocusPlan.list(UserDefaults.standard.data(forKey: "timers")) == hud.timers); shot("timers"); hud.focus(true) }
        after(0.8) { ok("it runs for 90 minutes", hud.focusLine == "Focus until \(timeText(Date().timeIntervalSince1970 + 5399.2))"); hud.focus(false); hud.remove(hud.timer); ok("and removed", hud.timer.short == "25 / 5" && hud.timers == FocusPlan.standard) }
        after(0.3) { hud.preview.kind = .live; hud.focus(true) }; after(0.8) { ok("the focus timer starts and shows", hud.focusLine?.hasPrefix("Focus until") == true && hud.shown == .focus); shot("focusing") }
        after(0.1) { hud.focus(false) }
        after(0.5) { ok("and stops", hud.focusLine == nil && hud.shown != .focus); hud.tab = .settings; hud.search.start(); hud.search.name = "London"; hud.search.go() }
        after(3) { ok("the city search finds cities", hud.search.found.count > 1); shot("search") }
        after(0.1) { if let c = hud.search.found.first { hud.city = c }; hud.search.stop(); hud.symbol = .glow }
        after(2.5) { ok("the weather follows the new city", hud.sky?.city == "London"); hud.enabled = false }
        after(0.6) { ok("switched off, nothing is drawn", hud.preview.live == nil && hud.line == "Off"); shot("off"); hud.tab = .faces }
        after(0.1) { hud.enabled = true; d.showWindow() }
        after(1) { let w = NSApp.windows.first { $0.title == "Keyboard HUD" && $0.isVisible && $0.styleMask.contains(.titled) }; ok("opening the app again shows a window", w != nil); save(w, "window") }
        after(0.3) { ok("the panel never stands still for long (\(Int(worst * 1000)) ms at \(String(format: "%.1f", when)) s)", worst < 0.4) }
        after(0.1) { UserDefaults.standard.removePersistentDomain(forName: Bundle.main.bundleIdentifier!); print(bad == 0 ? "all ok" : "\(bad) failed"); NSApp.terminate(nil) }
        next()
    }
}
