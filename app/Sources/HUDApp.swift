// Keyboard HUD: shows what is playing, the next event, the weather and a focus timer on the Epomaker Shadow-X's screen.
import SwiftUI

final class Delegate: NSObject, NSApplicationDelegate {
    static var hud: HUD?, shared: Delegate?
    private var window: NSWindow?
    func applicationDidFinishLaunching(_ n: Notification) {
        Self.shared = self
        #if UITEST
        UITest.start(self)
        #endif
    }
    /// Opening the app again, for example from the Finder, shows the settings in a window of their own.
    func applicationShouldHandleReopen(_ a: NSApplication, hasVisibleWindows: Bool) -> Bool { showWindow(); return false }
    func showWindow() {
        if window == nil, let h = Self.hud {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(h)))
            w.title = "Keyboard HUD"; w.styleMask = [.titled, .closable, .miniaturizable]; w.isReleasedWhenClosed = false; w.center(); window = w
        }
        NSApp.activate(ignoringOtherApps: true); window?.makeKeyAndOrderFront(nil)
    }
    func applicationWillTerminate(_ n: Notification) { Self.hud?.shutDown() }
}

@main struct HUDApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) private var delegate
    @StateObject private var hud: HUD
    init() { let h = HUD(); Delegate.hud = h; _hud = StateObject(wrappedValue: h) }
    var body: some Scene {
        MenuBarExtra { SettingsView(hud) } label: { Image(nsImage: hud.symbol.image(on: hud.state == .showing)) }.menuBarExtraStyle(.window)
    }
}
