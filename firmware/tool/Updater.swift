// Installs or restores the Shadow-X screen firmware. All rules about what may be sent, and when, are in this file.
import Foundation
import CryptoKit

/// 64-byte feature reports to and from the keyboard. `now` is in milliseconds and keeps counting while the Mac sleeps.
protocol Link {
    func send(_ packet: [UInt8]) throws
    func read() throws -> [UInt8]
    func sleep(_ ms: Int)
    /// Milliseconds the Mac has spent asleep in all. It grows with every sleep, however short, also those nobody is told about.
    func slept() -> Int
    func now() -> Int
}

struct Failure: Error { let text: String; var waiting = false; init(_ t: String, waiting: Bool = false) { text = t; self.waiting = waiting } }
private struct Stalled: Error {}

struct Firmware {
    let name, file, sha256: String
    let version: Int
    static let patched = Firmware(name: "live-draw firmware 0.48", file: "out/screen_v107_live.bin",
        sha256: "5746e39ceebf53ee260f46b4299fb2538cd36ce6495c2ffc0cb31fa23ef51d32", version: 0x0048)
    static let original = Firmware(name: "original firmware 1.07", file: "vendor/screen_v107.bin",
        sha256: "5dae12b5c7303d94bd3d99a20aaf01b37edc22eeef6b790a58ea96deaaa0e3a1", version: 0x0107)

    /// The part that is sent: everything after the bootloader, in 64-byte chunks. Only the two known files are accepted.
    func chunks(root: URL) throws -> [[UInt8]] {
        guard let d = try? Data(contentsOf: root.appendingPathComponent(file)) else { throw Failure("Cannot read \(file).") }
        guard SHA256.hash(data: d).map({ String(format: "%02x", $0) }).joined() == sha256 else {
            throw Failure("\(file) is not the file this tool was made for. Nothing was sent.") }
        var app = [UInt8](d.dropFirst(0x10000)); while app.count % 64 != 0 { app.append(0xFF) }
        return stride(from: 0, to: app.count, by: 64).map { Array(app[$0..<$0 + 64]) }
    }
}

enum Screen: Equatable { case running(Int), waitingForFirmware, silent }
func text(_ v: Int) -> String { String(format: "%x.%02x", v >> 8, v & 255) }

final class Updater {
    static let mainVersion = 0x0109                        // the only main-chip version this was prepared for
    let link: Link, say: (String) -> Void, progress: (Int) -> Void
    init(_ link: Link, say: @escaping (String) -> Void, progress: @escaping (Int) -> Void) { self.link = link; self.say = say; self.progress = progress }

    private func packet(_ bytes: [UInt8]) -> [UInt8] {
        var p = bytes + [UInt8](repeating: 0, count: 64 - bytes.count)
        p[7] = UInt8(255 - p[0..<7].reduce(0) { $0 + Int($1) } & 255); return p
    }
    private func ask(_ cmd: UInt8, wait: Int = 100) throws -> [UInt8] { try link.send(packet([cmd])); link.sleep(wait); return try link.read() }

    // MARK: questions (they change nothing)

    func mainChipVersion() throws -> Int {
        // No answer can mean an unfinished transfer: the main chip then takes questions as data. Four quiet seconds end that.
        for _ in 0..<5 { let r = try ask(0x80); if r[0] == 0x80, r[1] != 0 || r[2] != 0 { return Int(r[1]) | Int(r[2]) << 8 }; link.sleep(4_000) }
        throw Failure("The keyboard does not answer. Unplug it, plug it back in and try again.")
    }
    private func screenVersion() throws -> Int? { try screenVersion(wait: 150) }
    private func screenVersion(wait: Int) throws -> Int? {
        let r = try ask(0xAD, wait: wait); let v = Int(r[1]) | Int(r[2]) << 8
        return r[0] == 0xAD && r[7] == 0 && v != 0 ? v : nil    // byte 7 is only non-zero in an echo of the question
    }
    /// true: the updater answered. false: the normal firmware answered. nil: no answer yet.
    private func updaterAnswers() throws -> Bool? {
        guard try ask(0x80)[0] == 0x80 else { link.sleep(4_000); return nil }   // clears an old answer out of the main chip's reply buffer
        let r = try ask(0xB0, wait: 300)
        return r[0] == 0xB0 ? r[1] == 1 : nil
    }
    /// The main chip repeats an unanswered question for up to 32 seconds before it moves on, so waiting can take a while.
    private func wait<T>(upTo ms: Int, _ f: () throws -> T?) throws -> T? {
        let end = link.now() + ms
        while true { if let x = try f() { return x }; if link.now() >= end { return nil }; link.sleep(500) }
    }
    func screen() throws -> Screen {
        // Ask for the version once only. The updater does not know that question, and each one it leaves unanswered
        // keeps the main chip busy for up to 32 seconds.
        if let v = try screenVersion(wait: 1_000) { return .running(v) }
        say("The screen has not answered yet. Checking for up to a minute and a half…")
        if let up = try wait(upTo: 80_000, updaterAnswers) {
            if up { return .waitingForFirmware }
            if let v = try wait(upTo: 10_000, screenVersion) { return .running(v) }
        }
        return .silent
    }

    // MARK: changing the firmware

    /// Everything that must be true before anything is sent. Returns the screen's state.
    func check(_ fw: Firmware) throws -> Screen {
        let m = try mainChipVersion()
        guard m == Self.mainVersion else { throw Failure("The keyboard's main chip has version \(text(m)), not \(text(Self.mainVersion)). Nothing was changed.") }
        let s = try screen()
        switch s {
        case .running(let v) where v != Firmware.patched.version && v != Firmware.original.version:
            throw Failure("The screen has version \(text(v)), which this tool does not know. Nothing was changed.")
        case .silent: throw Failure("The screen does not answer. Unplug the keyboard, plug it back in and try again. Nothing was changed.")
        default: return s
        }
    }

    func write(_ fw: Firmware, _ chunks: [[UInt8]], from start: Screen) throws {
        if start == .waitingForFirmware { settle() } else {
            say("Switching the screen to update mode…")
            try link.send(packet([0x30, 0x55, 0xAA, 0x55, 0xAA])); link.sleep(3_000)
            switch try wait(upTo: 45_000, updaterAnswers) {
            case true?: break
            case false?: throw Failure("The screen stayed in its normal mode. Nothing was changed.")
            default: throw Failure("The screen did not confirm update mode.", waiting: true)
            }
        }
        for attempt in 1...3 {
            if attempt > 1 {
                say("Trying again (\(attempt) of 3)…"); settle()
                guard try wait(upTo: 100_000, updaterAnswers) == true else { break }
            }
            do {
                // Never send the file twice to have it checked against the flash: after a write error the updater answers
                // "refused" but still starts the firmware if the sum is right. Only a wrong sum keeps it in update mode.
                try send(chunks, pace: attempt == 1 ? 20 : 40)
                switch try finish(chunks) {
                case true?: break
                case false?: say("The screen refused the data: its checksum did not match."); continue
                default: say("The screen did not confirm the checksum.")
                }
            } catch is Stalled { say("The transfer was interrupted, for example by the Mac going to sleep."); continue }
            say("Waiting for the screen to restart…"); link.sleep(2_000)
            if let v = try wait(upTo: 45_000, screenVersion) {
                guard v == fw.version else { throw Failure("The screen restarted with version \(text(v)) instead of \(text(fw.version)).") }
                return
            }
        }
        throw Failure("The firmware was not installed.", waiting: true)
    }

    /// Silence lets an unfinished transfer time out: the main chip leaves data mode, and the updater restarts and erases again.
    private func settle() { say("Letting the screen's updater reset…"); link.sleep(8_000) }

    private func send(_ chunks: [[UInt8]], pace: Int) throws {
        say("Sending the firmware. Leave the keyboard plugged in and do not type on it.")
        try link.send(packet([0x31, UInt8(chunks.count & 255), UInt8(chunks.count >> 8)])); link.sleep(250)
        var last = link.now()
        for (i, c) in chunks.enumerated() {
            // The main chip leaves data mode after about 1.5 s of silence and would then read firmware bytes as commands.
            guard link.now() - last < 600 else { throw Stalled() }
            last = link.now(); try link.send(c)
            // The updater adds up bytes but does not count chunks, so it cannot notice a lost chunk of zeros. Only the original
            // file has such chunks (build.py marks them in the patched one). Give those, and the chunk before them, far more
            // time than they need.
            let zeros = !c.contains { $0 != 0 } || (i + 1 < chunks.count && !chunks[i + 1].contains { $0 != 0 })
            link.sleep(zeros ? 250 : pace)
            progress((i + 1) * 100 / chunks.count)
        }
        guard link.now() - last < 600 else { throw Stalled() }
        link.sleep(300)
        guard try ask(0x80)[0] == 0x80 else { throw Stalled() }  // still in data mode: something was lost
    }

    /// true: accepted. false: refused. nil: no answer.
    private func finish(_ chunks: [[UInt8]]) throws -> Bool? {
        let sum = UInt32(chunks.joined().reduce(0) { $0 + Int($1) })
        try link.send(packet([0xB1] + (0..<4).map { UInt8(sum >> (8 * $0) & 255) }))
        return try wait(upTo: 5_000) { let r = try self.link.read(); return r[0] == 0xB1 && (r[1] == 0x55 || r[1] == 0xAA) ? r[1] == 0x55 : nil }
    }
}
