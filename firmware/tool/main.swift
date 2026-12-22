// screenfw: install the live-draw screen firmware, or put the original back.
import Foundation

let usage = """
Usage: screenfw status     show which firmware the screen has (changes nothing)
       screenfw install    put the live-draw firmware 0.48 on the screen
       screenfw restore    put the original firmware 1.07 back
"""
func fail(_ s: String, _ code: Int32) -> Never { fflush(stdout); FileHandle.standardError.write(Data((s + "\n").utf8)); exit(code) }

setvbuf(stdout, nil, _IOLBF, 0)
var args = Array(CommandLine.arguments.dropFirst())
var root = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
if let e = Bundle.main.executableURL { root = e.resolvingSymlinksInPath().deletingLastPathComponent() }
if args.count == 3, args[1] == "--files" { root = URL(fileURLWithPath: args[2]); args.removeLast(2) }
guard args.count == 1, ["status", "install", "restore"].contains(args[0]) else { fail(usage, 2) }

let lock = open(NSTemporaryDirectory() + lockName, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
let tty = isatty(1) == 1; var shown = -1
do {
    // Both files are checked first, so the original is known to be at hand before anything is replaced.
    let files = try [Firmware.patched, .original].map { try $0.chunks(root: root) }
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure("Another copy of this tool is running.") }
    if let s = vendorSoftware() { throw Failure("\(s) is running. Quit the Epomaker software first.") }
    let link = try connect()
    let u = Updater(link, say: { print($0) }, progress: { p in
        guard p != shown, tty || p % 10 == 0 else { return }; shown = p
        print("\(tty ? "\r" : "")  \(p)%", terminator: tty && p < 100 ? "" : "\n"); fflush(stdout) })

    if args[0] == "status" {
        print("Main chip: \(text(try u.mainChipVersion()))")
        switch try u.screen() {
        case .running(let v): print("Screen: \(text(v))\(v == 0x48 ? " (live-draw firmware)" : v == 0x107 ? " (original firmware)" : "")")
        case .waitingForFirmware: print("Screen: waiting for firmware. Run install or restore.")
        case .silent: print("Screen: no answer")
        }
        exit(0)
    }
    let fw = args[0] == "install" ? Firmware.patched : .original, chunks = files[args[0] == "install" ? 0 : 1]
    let state = try u.check(fw)
    if state == .running(fw.version) { print("The screen already has the \(fw.name). Nothing to do."); exit(0) }
    if case .running(let v) = state { print("The screen now has version \(text(v)).") } else { print("The screen is waiting for firmware.") }
    print("""
    This will write the \(fw.name) to the keyboard's screen. It takes about a minute.
    The screen goes dark and the key lights go off meanwhile. The chip that runs the keys is not changed.
    Close any browser tab or app that configures the keyboard, and plug the Mac in if its battery is low.
    Type \(args[0]) to continue:
    """)
    guard readLine()?.trimmingCharacters(in: .whitespaces) == args[0] else { fail("Cancelled. Nothing was changed.", 1) }
    let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled, .latencyCritical], reason: "Updating the keyboard's screen")
    for s in [SIGINT, SIGHUP, SIGTERM] { signal(s, SIG_IGN) }      // stopping halfway is recoverable, but pointless
    try u.write(fw, chunks, from: state)
    ProcessInfo.processInfo.endActivity(awake)
    print("Done. The screen now has the \(fw.name).")
} catch let f as Failure {
    if f.waiting { fail(f.text + "\nThe screen is probably dark and waiting for firmware. That is safe, and it stays that way when unplugged.\nUnplug the keyboard, plug it back in, then run install or restore again.", 3) }
    fail(f.text, 1)
} catch { fail("\(error)", 1) }
