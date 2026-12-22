// livetest: live-drawing tests on the Shadow-X's screen. Writes nothing to flash.
//   livetest            speed test, about 45 seconds
//   livetest --player   a pretend music player, to see how much the key lights blink in normal use, about 40 seconds
import Foundation
import CoreGraphics
import CoreText

func fail(_ s: String) -> Never { fflush(stdout); FileHandle.standardError.write(Data((s + "\n").utf8)); exit(1) }
setvbuf(stdout, nil, _IOLBF, 0)
let short = CommandLine.arguments.contains("--short")

/// Draws with the usual Mac routines. (0, 0) is the top left corner.
func paint(_ f: (CGContext) -> Void) -> Picture {
    let w = Picture.width, h = Picture.height
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.translateBy(x: 0, y: CGFloat(h)); c.scaleBy(x: 1, y: -1); f(c); var p = Picture(); let d = c.data!.assumingMemoryBound(to: UInt8.self)
    for x in 0..<w { for y in 0..<h { let i = (y * w + x) * 4; p.pixels[x * h + y] = UInt16(d[i] >> 3) << 11 | UInt16(d[i + 1] >> 2) << 5 | UInt16(d[i + 2] >> 3) } }
    return p
}
func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
let white = color(1, 1, 1), black = color(0, 0, 0), gray = color(0.6, 0.6, 0.65)
func fill(_ c: CGContext, _ k: CGColor, _ x: Int, _ y: Int, _ w: Int, _ h: Int) { c.setFillColor(k); c.fill(CGRect(x: x, y: y, width: w, height: h)) }
func write(_ c: CGContext, _ s: String, _ size: CGFloat, _ k: CGColor, _ y: CGFloat) {
    let font = CTFontCreateUIFontForLanguage(.emphasizedSystem, size, nil)!
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [kCTFontAttributeName as NSAttributedString.Key: font, kCTForegroundColorAttributeName as NSAttributedString.Key: k]))
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: (96 - CTLineGetTypographicBounds(line, nil, nil, nil)) / 2, y: y); CTLineDraw(line, c)
}
let names = ["RED", "GREEN", "BLUE", "WHITE"], bars = [color(1, 0, 0), color(0, 1, 0), color(0, 0, 1), white]
let card = paint { c in
    fill(c, white, 0, 0, 96, 160); fill(c, black, 1, 1, 94, 158); write(c, "LIVE", 26, white, 30)
    for i in 0..<4 { fill(c, bars[i], 6, 40 + 28 * i, 84, 24); write(c, names[i], 12, i == 1 || i == 3 ? black : white, CGFloat(56 + 28 * i)) }
}
func motion(_ i: Int) -> Picture { paint { c in
    fill(c, black, 0, 0, 96, 160); write(c, "MOVING", 16, gray, 24); write(c, "\(i)", 30, white, 66)
    let t = i * 3 % 156, x = t < 78 ? t : 156 - t; c.setFillColor(color(0.2, 0.8, 1)); c.fillEllipse(in: CGRect(x: x + 1, y: 100, width: 16, height: 16))
} }
func panel(_ i: Int) -> Picture { paint { c in
    fill(c, [color(0.1, 0.2, 0.5), color(0.5, 0.15, 0.1), color(0.1, 0.4, 0.2)][i % 3], 0, 0, 96, 160)
    write(c, "WHOLE", 18, white, 40); write(c, "SCREEN", 18, white, 62); write(c, "\(i + 1)", 40, white, 115)
} }
func player(_ second: Int, clock: Bool) -> Picture { paint { c in
    fill(c, black, 0, 0, 96, 160); fill(c, color(0.95, 0.35, 0.3), 18, 10, 60, 60); fill(c, color(1, 0.75, 0.3), 33, 25, 30, 30)
    write(c, "Test Song", 15, white, 92); write(c, "The Demo Band", 11, gray, 108)
    fill(c, color(0.25, 0.25, 0.3), 6, 120, 84, 4); fill(c, white, 6, 120, second * 84 / 210, 4)
    if clock { write(c, String(format: "%d:%02d", second / 60, second % 60), 14, gray, 144) }
} }
func report(_ name: String, _ ms: [Int], _ pages: Int, _ packets: Int) {
    let s = ms.sorted(), avg = Double(ms.reduce(0, +)) / Double(ms.count)
    print(String(format: "%@: %d frames, typical %d ms, slowest %d ms, %.1f frames a second (%.1f pages and %.0f packets per frame)", name, ms.count, s[s.count / 2], s.last!, 1000 / avg, Double(pages) / Double(ms.count), Double(packets) / Double(ms.count)))
}

do {
    let lock = open(NSTemporaryDirectory() + lockName, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure("screenfw or another test is running.") }
    if let s = vendorSoftware() { throw Failure("\(s) is running. Quit the Epomaker software first.") }
    let link = try connect(), screen = LiveScreen(link)
    func timed(_ f: () throws -> Int) throws -> (Int, Int) { let t = link.now(), n = try f(); screen.settle(n); return (link.now() - t, n) }
    try screen.begin(); print("Live drawing is on.")

    if CommandLine.arguments.contains("--player") {
        for (name, clock) in [("With a clock that counts seconds", true), ("With the progress bar only", false)] {
            print("\(name)…"); var pages = 0; let start = link.now(), seconds = short ? 6 : 18
            try screen.show(player(60, clock: clock))
            for s in 1...seconds { link.sleep(max(0, start + s * 1000 - link.now())); pages += try screen.show(player(60 + s, clock: clock)) }
            print("  \(pages) updates in \(seconds) seconds")
        }
        if short {                              // music paused: the same picture for longer than the screen stays in live mode by itself
            for _ in 0..<24 { link.sleep(1000); try screen.show(player(66, clock: false)) }; try screen.show(player(90, clock: true)); print("  still on after a long pause")
        }
        try screen.check(); try screen.end(); try screen.check(); print("Live drawing is off. The screen shows its own picture again."); exit(0)
    }
    let (t, n) = try timed { try screen.draw(card) }; try screen.check(); print("Test picture: \(n) pages, on the screen after about \(t) ms")
    if let w = try screen.measureWait() { print("The keyboard passes a picture on \(w) ms after its last packet, so one tick is about \(String(format: "%.1f", Double(w) / 50)) ms") }
    else { print("The wait before a picture is passed on could not be measured; using \(screen.quiet) ms") }
    let s = try (0..<3).flatMap { _ in try screen.stalls() }; print("Main chip busy while passing on 3 pages: " + (s.isEmpty ? "never over 4 ms" : s.map { "\($0.1) ms (at \($0.0))" }.joined(separator: ", ")))
    link.sleep(short ? 500 : 6_000)

    screen.settle(try screen.draw(motion(0)))
    var ms = [Int](), pages = 0, before = screen.packetsSent, start = link.now(), i = 0
    while link.now() - start < (short ? 2_500 : 20_000) {
        i += 1; let p = motion(i), (t, n) = try timed { try screen.draw(p, Box(x: 0, y: 42, w: 96, h: 76)) }
        ms.append(t); pages += n
    }
    report("Moving parts", ms, pages, screen.packetsSent - before); try screen.check()

    ms = []; pages = 0; before = screen.packetsSent; start = link.now(); i = 0
    while link.now() - start < (short ? 1_500 : 8_000) { let (t, n) = try timed { try screen.draw(panel(i)) }; ms.append(t); pages += n; i += 1; link.sleep(short ? 0 : 200) }
    report("Whole screen", ms, pages, screen.packetsSent - before); try screen.check()

    try screen.end(); try screen.check(); print("Live drawing is off. The screen shows its own picture again.")
} catch let f as Failure { fail(f.text) } catch { fail("\(error)") }
