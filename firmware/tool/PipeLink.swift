// Test build only: talks to the emulated keyboard over two pipes. That build does not contain USBLink.swift, so it has no USB code.
import Foundation

final class PipeLink: Link {
    let out: Int32 = 3, back: Int32 = 4
    init() { _ = call([0x4F], 1) }
    private func call(_ b: [UInt8], _ n: Int) -> [UInt8] {
        guard Darwin.write(out, b, b.count) == b.count else { exit(99) }
        var r = [UInt8]()
        while r.count < n { var t = [UInt8](repeating: 0, count: n - r.count); let k = Darwin.read(back, &t, t.count); if k <= 0 { exit(99) }; r += t[0..<k] }
        return r
    }
    private func time(_ r: [UInt8]) -> Int { r.reversed().reduce(0) { $0 << 8 | Int($1) } }
    private let lost = Failure("The connection to the keyboard was lost.", waiting: true)
    func send(_ p: [UInt8]) throws { precondition(p.count == 64); if call([0x53] + p, 1)[0] != 0 { throw lost } }
    func read() throws -> [UInt8] { let r = call([0x47], 65); if r[0] != 0 { throw lost }; return Array(r.dropFirst()) }
    func sleep(_ ms: Int) { _ = call([0x57] + (0..<4).map { UInt8(ms >> (8 * $0) & 255) }, 4) }
    func slept() -> Int { time(call([0x5A], 4)) }
    func now() -> Int { time(call([0x54], 4)) }
}
func connect() throws -> Link { PipeLink() }
let lockName = "shadowx-screenfw-test-\(getppid()).lock"      // tests run side by side
