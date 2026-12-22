// Makes the next frame of a GIF small enough for the keyboard: it is sent in pages of 4 KB, and every page makes the key lights blink.
import CoreGraphics
import Foundation

extension Picture {
    /// The pixels as the keyboard gets them.
    var exact: CGImage {
        var d = [UInt8](repeating: 255, count: Self.width * Self.height * 4)
        for x in 0..<Self.width { for y in 0..<Self.height { let v = Int(pixels[x * Self.height + y]), i = (y * Self.width + x) * 4; d[i] = UInt8((v >> 11) * 255 / 31); d[i + 1] = UInt8((v >> 5 & 63) * 255 / 63); d[i + 2] = UInt8((v & 31) * 255 / 31) } }
        return CGImage(width: Self.width, height: Self.height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: Self.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(d) as CFData)!, decode: nil, shouldInterpolate: true, intent: .defaultIntent)!
    }
}

/// The picture closest to `new` that takes at most `pages` pages when `old` is on the screen. Small differences are left out:
/// pixels that hardly changed stay as they are, and similar neighbors get one color, because runs of equal pixels take little room.
func squeeze(_ new: Picture, onto old: Picture, pages: Int) -> Picture {
    let steps = [0, 4, 8, 12, 17, 23, 31, 42, 56, 76, 104, 145, 255]; var no = -1, yes = steps.count - 1, best = simpler(new, old, 255)
    while yes - no > 1 { let m = (no + yes) / 2, p = simpler(new, old, steps[m]); if LiveScreen.plan(from: old, to: p).count <= pages { yes = m; best = p } else { no = m } }
    return best
}
private func simpler(_ new: Picture, _ old: Picture, _ t: Int) -> Picture {
    if t == 0 { return new }
    func parts(_ v: UInt16) -> (Int, Int, Int) { let v = Int(v); return ((v >> 11) * 255 / 31, (v >> 5 & 63) * 255 / 63, (v & 31) * 255 / 31) }
    var p = new; for i in 0..<p.pixels.count where p.pixels[i] != old.pixels[i] { let a = parts(p.pixels[i]), b = parts(old.pixels[i]); if max(abs(a.0 - b.0), abs(a.1 - b.1), abs(a.2 - b.2)) <= t { p.pixels[i] = old.pixels[i] } }
    for b in LiveScreen.changed(from: old, to: p) {            // only where something is sent anyway, in the order in which it is sent
        var run = [Int](); run.reserveCapacity(b.w * b.h); var low = (0, 0, 0), high = (0, 0, 0)
        func close() { if run.count > 1 { let c = ((low.0 + high.0) / 2, (low.1 + high.1) / 2, (low.2 + high.2) / 2), v = UInt16(((c.0 * 31 + 127) / 255) << 11 | ((c.1 * 63 + 127) / 255) << 5 | (c.2 * 31 + 127) / 255); for i in run { p.pixels[i] = v } }; run.removeAll(keepingCapacity: true) }
        for x in b.x..<b.x + b.w { for y in b.y..<b.y + b.h {
            let i = x * Picture.height + y, c = parts(p.pixels[i])
            if !run.isEmpty { let l = (min(low.0, c.0), min(low.1, c.1), min(low.2, c.2)), h = (max(high.0, c.0), max(high.1, c.1), max(high.2, c.2)); if max(h.0 - l.0, h.1 - l.1, h.2 - l.2) <= t { low = l; high = h; run.append(i); continue }; close() }
            low = c; high = c; run.append(i)
        } }
        close()
    }
    return p
}
