// Draws on the Shadow-X's screen from RAM. Needs the live-draw firmware (0.48); writes nothing to flash.
import CoreGraphics
import Foundation

/// A 96 x 160 picture, column by column, RGB565.
struct Picture: Equatable {
    static let width = 96, height = 160
    var pixels = [UInt16](repeating: 0, count: width * height)
    var fine: CGImage?                                         // the same picture with more detail, for a preview on the Mac; never sent
    static func == (a: Picture, b: Picture) -> Bool { a.pixels == b.pixels }
}
struct Box { var x = 0, y = 0, w = Picture.width, h = Picture.height }

final class LiveScreen {
    private let link: Link, updater: Updater
    private(set) var on = false
    private(set) var packetsSent = 0
    private(set) var lastAnswer = [UInt8]()                    // to the last version question, for the log
    /// Milliseconds the main chip waits after the last page before it passes pages on: 50 of its ticks. See `measureWait`.
    private(set) var quiet = 100
    private var shown: Picture?, lastPage = 0
    init(_ link: Link) { self.link = link; updater = Updater(link, say: { print($0) }, progress: { _ in }) }

    /// The original firmware would write every page to its flash as a picture, so nothing is sent unless 0.48 answers.
    func begin() throws {
        guard try updater.mainChipVersion() == Updater.mainVersion else { throw Failure("The keyboard's main chip has an unknown version. Nothing was sent.") }
        guard try updater.screen() == .running(Firmware.patched.version) else { throw Failure("The screen does not have the live-draw firmware. Nothing was sent.") }
        try send([0xA5, 0, 1, 0, 0x00, 0x10, 0], Array("HUD1".utf8)); 
        // The main chip turns the key lights off at this command, and on again after 500 ticks (1 s) without a page. Updates that
        // come every second would keep them off for good, so let that second pass first. After that they stay on.
        link.sleep(1_300); on = true; shown = nil; lastPage = link.now()
    }
    /// The screen goes back to its own picture. It also does so by itself after 10,000 ticks without a page.
    func end() throws { if on { on = false; try page(op: 1); link.sleep(500) } }

    /// Shows a picture by sending only the part that changed, and nothing if nothing did. Returns the number of pages used.
    /// Call it at least once a second, also when nothing changes: it then keeps live drawing on with one empty page every 8 seconds.
    /// Change the picture rarely: for every page, however little is in it, the main chip sends 4096 bytes
    /// to the screen. That takes 20.5 ms, in which it does not refresh the key lights: they blink faintly.
    @discardableResult func show(_ p: Picture) throws -> Int {
        // A longer gap, such as the Mac sleeping, may have ended live drawing: check the firmware again and start over.
        if link.now() - lastPage > 9_500 { on = false; try begin() }
        let pages = Self.plan(from: shown, to: p)
        if pages.isEmpty {
            // The screen goes back to its own picture after 10,000 ticks without a page, which is 10 to 20 s.
            if link.now() - lastPage > 8_000 { try page(op: 2); settle(1) }
            return 0
        }
        shown = nil; try send(pages); settle(pages.count); shown = p; return pages.count     // after a failure the next call sends everything
    }
    /// The changed parts together or one by one, whichever takes fewer pages: a clock and a title far apart are cheaper one by one.
    static func plan(from a: Picture?, to b: Picture) -> [(Box, [UInt8])] {
        let parts = changed(from: a, to: b); if parts.isEmpty { return [] }
        let all = pages(b, around(parts)); if parts.count == 1 || all.count == 1 { return all }
        let each = parts.flatMap { pages(b, $0) }; return each.count < all.count ? each : all
    }
    /// The parts that differ, from top to bottom, with at least 4 unchanged rows between them.
    static func changed(from a: Picture?, to b: Picture) -> [Box] {
        guard let a else { return [Box()] }
        var x0 = [Int](repeating: Picture.width, count: Picture.height), x1 = [Int](repeating: -1, count: Picture.height), out = [Box]()
        for (i, v) in b.pixels.enumerated() where v != a.pixels[i] { let x = i / Picture.height, y = i % Picture.height; x0[y] = min(x0[y], x); x1[y] = max(x1[y], x) }
        for y in 0..<Picture.height where x1[y] >= 0 {
            let row = Box(x: x0[y], y: y, w: x1[y] - x0[y] + 1, h: 1)
            if let l = out.last, y - (l.y + l.h) < 4 { out[out.count - 1] = around([l, row]) } else { out.append(row) }
        }
        return out
    }
    static func around(_ b: [Box]) -> Box { let x = b.map(\.x).min()!, y = b.map(\.y).min()!; return Box(x: x, y: y, w: b.map { $0.x + $0.w }.max()! - x, h: b.map { $0.y + $0.h }.max()! - y) }

    /// Sends one part of a picture. Returns the number of pages used. Call `settle` before the next one.
    @discardableResult func draw(_ p: Picture, _ b: Box = Box()) throws -> Int {
        precondition(on && b.x >= 0 && b.y >= 0 && b.w > 0 && b.h > 0 && b.x + b.w <= Picture.width && b.y + b.h <= Picture.height)
        return try send(Self.pages(p, b))
    }
    static func pages(_ p: Picture, _ b: Box) -> [(Box, [UInt8])] {
        var x = b.x, out = [(Box, [UInt8])]()
        while x < b.x + b.w {
            // As many columns as fit: more columns never take less room, so halve the range. One column always fits.
            func part(_ w: Int) -> [UInt8] { pack(p, Box(x: x, y: b.y, w: w, h: b.h)) }
            var w = b.x + b.w - x, best = part(w)
            if best.count > 4084 { var no = w; w = 1; while no - w > 1 { let m = (no + w) / 2; if part(m).count > 4084 { no = m } else { w = m } }; best = part(w) }
            out.append((Box(x: x, y: b.y, w: w, h: b.h), best)); x += w
        }
        return out
    }
    @discardableResult private func send(_ pages: [(Box, [UInt8])]) throws -> Int {
        for (n, g) in pages.enumerated() { if n > 0, n % 8 == 0 { settle(8) }; try page(op: 0, g.0, g.1) }      // the main chip has room for 10
        return pages.count
    }
    /// Waits long enough for the pages just sent to be on the screen. The keyboard gives no sign of that: questions overtake
    /// waiting pages. A page takes 20.5 ms on the wire between the chips, and the screen then needs time to draw it.
    func settle(_ pages: Int) { link.sleep(quiet + 30 * pages + 20) }

    /// Is the answer to a version question there after `ms`? The answer is lost if it is read too early, so this reads once.
    func answers(within ms: Int) throws -> Bool { try send([0xAD, 0, 0, 0, 0, 0, 0]); link.sleep(ms); let r = try link.read(); lastAnswer = r; return r[0] == 0xAD && r[7] == 0 && r[1] == 0x48 }
    func check() throws { for _ in 0..<5 { if try answers(within: 200) { return }; link.sleep(300) }; throw Failure("The screen stopped answering. Unplug the keyboard and plug it back in.") }

    /// Behind a fresh page a question waits exactly as long as the page does, so the time of its answer shows the wait.
    func measureWait() throws -> Int? {
        func early(_ ms: Int) throws -> Bool { try page(op: 2); let a = try answers(within: ms); link.sleep(300); return a }
        var no = 10, yes = 250; guard try early(yes) else { return nil }
        while yes - no > 2 { let m = (no + yes) / 2; if try early(m) { yes = m } else { no = m } }
        guard try early(yes + 5), try !early(max(1, no - 5)) else { return nil }
        quiet = yes; return yes
    }
    /// How long the main chip keeps the Mac waiting while it passes one page on: (ms after the page, length), if over 4 ms.
    func stalls() throws -> [(Int, Int)] {
        try page(op: 2); let start = link.now(); var out = [(Int, Int)]()
        while link.now() - start < quiet + 100 {
            let t = link.now(); try send([0x80, 0, 0, 0, 0, 0, 0]); _ = try link.read(); let d = link.now() - t
            if d > 4 { out.append((t - start, d)) }
        }
        return out
    }

    /// Runs of 2...129 equal pixels become two items, 128 or fewer different ones are sent as they are.
    static func pack(_ p: Picture, _ b: Box) -> [UInt8] {
        var v = [UInt16](); v.reserveCapacity(b.w * b.h); var out = [UInt8](), i = 0, from = 0
        for x in b.x..<b.x + b.w { v += p.pixels[x * Picture.height + b.y ..< x * Picture.height + b.y + b.h] }
        func literal(_ to: Int) { while from < to { let n = min(128, to - from); out.append(UInt8(n - 1)); for q in v[from..<from + n] { out.append(UInt8(q >> 8)); out.append(UInt8(q & 255)) }; from += n } }
        while i < v.count {
            var n = 1; while i + n < v.count, v[i + n] == v[i], n < 129 { n += 1 }
            if n > 1 { literal(i); out += [UInt8(n + 126), UInt8(v[i] >> 8), UInt8(v[i] & 255)]; from = i + n }
            i += n
        }
        literal(v.count); return out
    }
    private func page(op: UInt8, _ b: Box = Box(x: 0, y: 0, w: 0, h: 0), _ data: [UInt8] = []) throws {
        let body = [op, 0, UInt8(data.count & 255), UInt8(data.count >> 8), UInt8(b.x), UInt8(b.y), UInt8(b.w), UInt8(b.h)] + data
        var a = 0, c = 0; for x in body { a += Int(x); c = (c + a) & 0xFFFF }
        let used = [0x48, 0x4C, UInt8(c & 255), UInt8(c >> 8)] + body, full = used + [UInt8](repeating: 0, count: 4096 - used.count)
        for i in 0...73 where i * 56 < used.count || i == 73 {      // piece 73 completes the page; unused ones in between are left out
            let d = Array(full[i * 56..<min(4096, i * 56 + 56)]); try send([0x25, 0, 0, 0, UInt8(i), 0, UInt8(d.count)], d) }
        lastPage = link.now()
    }
    private func send(_ head: [UInt8], _ data: [UInt8] = []) throws {
        var p = head + [UInt8(255 - head.reduce(0) { $0 + Int($1) } & 255)] + data; p += [UInt8](repeating: 0, count: 64 - p.count)
        try link.send(p); packetsSent += 1
    }
}
