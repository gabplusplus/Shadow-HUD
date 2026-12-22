// Drawing shared by the screens. The origin is the top left corner.
import AppKit
import CoreImage
import CoreText

/// The screen has only 32 to 64 steps per color. `dither` hides them in soft color gradients.
/// Everything is drawn a second time, `fine` times larger, for a sharp preview on the Mac.
let fine = 3
func paint(dither: Bool = false, detail: Bool = true, _ f: (CGContext) -> Void) -> Picture {
    let w = Picture.width, h = Picture.height
    func canvas(_ k: Int) -> CGContext {
        let c = CGContext(data: nil, width: w * k, height: h * k, bitsPerComponent: 8, bytesPerRow: w * k * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.translateBy(x: 0, y: CGFloat(h * k)); c.scaleBy(x: CGFloat(k), y: -CGFloat(k)); c.interpolationQuality = .high; f(c); return c
    }
    let c = canvas(1), d = c.data!.assumingMemoryBound(to: UInt8.self); var p = Picture(); if detail { p.fine = canvas(fine).makeImage() }
    let bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
    for x in 0..<w { for y in 0..<h {
        let i = (y * w + x) * 4, n = dither ? bayer[y % 4 * 4 + x % 4] : 0
        let r = min(255, Int(d[i]) + n / 2) >> 3, g = min(255, Int(d[i + 1]) + n / 4) >> 2, b = min(255, Int(d[i + 2]) + n / 2) >> 3; p.pixels[x * h + y] = UInt16(r << 11 | g << 5 | b)
    } }
    return p
}
/// Shadows ignore the scale of the drawing, so it is worked in here.
func shadow(_ c: CGContext, _ down: CGFloat = 1, _ blur: CGFloat = 3, _ alpha: CGFloat = 0.5) { let k = c.ctm.a; c.setShadow(offset: CGSize(width: 0, height: -down * k), blur: blur * k, color: CGColor(gray: 0, alpha: alpha)) }
func rgb(_ v: Int, _ alpha: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: alpha) }
func mix(_ a: Int, _ b: Int, _ k: Double) -> Int { [16, 8, 0].reduce(0) { $0 | Int(Double(a >> $1 & 255) * (1 - k) + Double(b >> $1 & 255) * k) << $1 } }
/// From top to bottom, reaching the last color at `end`.
func gradient(_ c: CGContext, _ colors: [Int], end: CGFloat = 160) {
    c.drawLinearGradient(CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: colors.map { rgb($0) } as CFArray, locations: nil)!, start: .zero, end: CGPoint(x: 0, y: end), options: .drawsAfterEndLocation) }
func round(_ size: CGFloat, _ weight: NSFont.Weight) -> NSFont { let f = NSFont.systemFont(ofSize: size, weight: weight); return f.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? f }

/// Draws again only when what it shows has changed.
final class Cache {
    private var key: String?, picture: Picture?
    func get(_ k: String, _ draw: () -> Picture) -> Picture { if k != key || picture == nil { key = k; picture = draw() }; return picture! }
}

private func formatter(_ template: String, without: String) -> DateFormatter {
    let f = DateFormatter(); f.timeZone = .autoupdatingCurrent; var p = DateFormatter.dateFormat(fromTemplate: template, options: 0, locale: .current) ?? template
    for x in without { p = p.replacingOccurrences(of: String(x), with: "") }; f.dateFormat = p.trimmingCharacters(in: .whitespaces); return f
}
private let hours = formatter("jmm", without: "a"), dates = formatter("EEEdMMM", without: ","), days = formatter("d", without: "")
/// The time as this Mac writes it, without AM and PM to save room.
func timeText(_ t: Double) -> String { hours.string(from: Date(timeIntervalSince1970: t)) }
func dateText(_ t: Double) -> String { dates.string(from: Date(timeIntervalSince1970: t)) }
func dayNumber(_ t: Double) -> String { days.string(from: Date(timeIntervalSince1970: t)) }

func image(_ c: CGContext, _ i: CGImage, _ r: CGRect) { c.saveGState(); c.translateBy(x: r.minX, y: r.maxY); c.scaleBy(x: 1, y: -1); c.draw(i, in: CGRect(origin: .zero, size: r.size)); c.restoreGState() }

/// The largest size, up to `size`, at which the text is no wider than `room`.
func fit(_ s: String, _ room: CGFloat, _ size: CGFloat, _ font: (CGFloat) -> NSFont) -> NSFont {
    var z = size; while z > 7, NSAttributedString(string: s, attributes: [.font: font(z)]).size().width > room { z -= 0.5 }; return font(z)
}
/// Breaks text into at most `most` lines; the last one ends in "…" if there is more.
func lines(_ s: String, _ font: NSFont, _ color: CGColor, _ width: Double, _ most: Int) -> [CTLine] {
    guard !s.isEmpty else { return [] }
    let a = NSAttributedString(string: String(s.prefix(300)).replacingOccurrences(of: "\n", with: " "), attributes: [.font: font, NSAttributedString.Key(kCTForegroundColorAttributeName as String): color])
    let setter = CTTypesetterCreateWithAttributedString(a); var out = [CTLine](), i = 0
    while i < a.length, out.count < most {
        let n = max(1, CTTypesetterSuggestLineBreak(setter, i, width))
        if out.count == most - 1, i + n < a.length {
            let rest = CTTypesetterCreateLine(setter, CFRange(location: i, length: a.length - i)), dots = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: a.attributes(at: 0, effectiveRange: nil)))
            out.append(CTLineCreateTruncatedLine(rest, width, .end, dots) ?? rest); break
        }
        out.append(CTTypesetterCreateLine(setter, CFRange(location: i, length: n))); i += n
    }
    return out
}
func put(_ c: CGContext, _ l: CTLine, _ x: CGFloat, _ y: CGFloat, _ align: CGFloat) {
    let w = CTLineGetTypographicBounds(l, nil, nil, nil) - CTLineGetTrailingWhitespaceWidth(l)
    c.textMatrix = CGAffineTransform(scaleX: 1, y: -1); c.textPosition = CGPoint(x: (x - w * align).rounded(), y: y); CTLineDraw(l, c)
}

private let blur = CIContext(options: [.cacheIntermediates: false])
/// The colors of a picture as a background: softly blurred and dark enough for white text.
func soften(_ art: CGImage) -> CGImage? {
    let all = CGRect(x: 0, y: 0, width: 96, height: 160), space = CGColorSpace(name: CGColorSpace.sRGB)!
    func canvas(_ w: Int, _ h: Int) -> CGContext { let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!; c.interpolationQuality = .high; return c }
    let c = canvas(96, 160), k = max(96 / CGFloat(art.width), 160 / CGFloat(art.height)), w = CGFloat(art.width) * k, h = CGFloat(art.height) * k; c.draw(art, in: CGRect(x: 48 - w / 2, y: 80 - h / 2, width: w, height: h))
    guard let i = c.makeImage() else { return nil }
    let soft = CIImage(cgImage: i).clampedToExtent().applyingGaussianBlur(sigma: 16).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.35]).cropped(to: all)
    guard let blurred = blur.createCGImage(soft, from: all) else { return nil }
    let dot = canvas(1, 1); dot.draw(blurred, in: CGRect(x: 0, y: 0, width: 1, height: 1)); let d = dot.data!.assumingMemoryBound(to: UInt8.self), light = (0.3 * Double(d[0]) + 0.59 * Double(d[1]) + 0.11 * Double(d[2])) / 255
    c.draw(blurred, in: all); c.setFillColor(CGColor(gray: 0, alpha: max(0.2, 1 - 0.3 / max(light, 0.01)))); c.fill(all); return c.makeImage()
}
