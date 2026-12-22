import Foundation

/// USB connection that also keeps the firmware tool out while the app draws.
private final class GuardedLink: Link {
    private let usb: Link, lock: Int32
    init() throws {
        lock = open(NSTemporaryDirectory() + lockName, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { if lock >= 0 { close(lock) }; throw Failure("The firmware tool is using the keyboard") }
        do { if vendorSoftware() != nil { throw Failure("Quit the Epomaker software first") }; usb = try connect() } catch { close(lock); throw error }
    }
    deinit { close(lock) }
    func send(_ p: [UInt8]) throws { try usb.send(p) }
    func read() throws -> [UInt8] { try usb.read() }
    func sleep(_ ms: Int) { usb.sleep(ms) }
    func slept() -> Int { usb.slept() }
    func now() -> Int { usb.now() }
}
func openKeyboard() throws -> Link { try GuardedLink() }
