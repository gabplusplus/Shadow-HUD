// Faces: what the keyboard's screen can show. Default faces (weather, clock, own photos and GIFs) show while nothing else is going on;
// a face set is one or more of them, taking turns. Activity faces (song, event, rain, focus timer) cover them by themselves.
import AppKit
import ImageIO

/// Something small on top of a photo or GIF. `spot` is one of nine places, row by row from the top left.
struct Complication: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable { case time, date, weather }
    var kind: Kind, spot: Int, large: Bool
}
struct CustomFace: Codable, Equatable, Identifiable {
    /// How a GIF moves: the shortest time between two steps, and the most pages for one. The keyboard takes about 6 pages a second,
    /// so a step that needs two pages also takes twice as long.
    enum Motion: String, Codable, CaseIterable {
        case smooth, balanced, calm
        var every: Double { switch self { case .smooth, .balanced: return CustomFace.page; case .calm: return 1 } }
        var pages: Int { switch self { case .smooth: return 1; case .balanced: return 2; case .calm: return 4 } }
    }
    static let page = 0.17                                     // seconds for one page
    var id = UUID().uuidString
    var name: String, file: String
    var moves = false, fill = true, shift = 0.5, motion = Motion.balanced, extras = [Complication]()
}
enum Face: Equatable {
    case weather, clock, custom(CustomFace)
    var id: String { switch self { case .weather: return "weather"; case .clock: return "clock"; case .custom(let f): return f.id } }
}
struct FaceSet: Codable, Equatable, Identifiable {
    static let times: [Double] = [10, 30, 60, 300, 900, 3600]
    var id = UUID().uuidString
    var name: String, faces: [String]
    var every = 60.0
}

/// Copies of the chosen pictures, in the app's own folder. The originals are never changed.
enum FaceFiles {
    static var folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier ?? "local.hud").appendingPathComponent("Faces")
    static func add(_ url: URL) throws -> CustomFace {
        guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 <= 60_000_000 else { throw Failure("This file is too large. The limit is 60 MB.") }
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(s) > 0 else { throw Failure("This file is not a picture the Mac can read.") }
        let small = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 1200] as [CFString: Any]
        guard let still = CGImageSourceCreateThumbnailAtIndex(s, 0, small as CFDictionary) else { throw Failure("This file is not a picture the Mac can read.") }
        var f = CustomFace(name: String(url.deletingPathExtension().lastPathComponent.prefix(24)), file: ""); f.moves = CGImageSourceGetCount(s) > 1 && FaceArt.delay(s, 0) != nil
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if f.moves { f.file = f.id + ".gif"; try FileManager.default.copyItem(at: url, to: folder.appendingPathComponent(f.file)) }
        else {                                                 // smaller, upright, and without the place where it was taken
            f.file = f.id + ".png"; guard let d = CGImageDestinationCreateWithURL(folder.appendingPathComponent(f.file) as CFURL, "public.png" as CFString, 1, nil) else { throw Failure("The picture could not be saved.") }
            CGImageDestinationAddImage(d, still, nil); guard CGImageDestinationFinalize(d) else { throw Failure("The picture could not be saved.") }
        }
        return f
    }
    static func remove(_ f: CustomFace) { try? FileManager.default.removeItem(at: folder.appendingPathComponent(f.file)); FaceArt.shared.forget(f.file) }
}

/// Reads photos and GIFs in the background and keeps the ones in use, already small. Used from several threads.
final class FaceArt {
    struct Art { var frames: [CGImage], length = 0.0, soft: CGImage?; var bytes: Int { frames.reduce(0) { $0 + $1.bytesPerRow * $1.height } } }
    enum State { case loading, failed, ready(Art) }
    static let shared = FaceArt(), most = 100, room = 80_000_000
    var loaded: (() -> Void)?
    private var known = [String: State](), used = [String](); private let lock = NSLock(), queue = DispatchQueue(label: "faces", qos: .userInitiated)

    @discardableResult func get(_ file: String) -> State {
        lock.lock(); defer { lock.unlock() }; used.removeAll { $0 == file }; used.append(file)
        if let s = known[file] { return s }
        known[file] = .loading
        queue.async {
            let a = autoreleasepool { Self.load(FaceFiles.folder.appendingPathComponent(file)) }
            self.lock.lock(); if self.known[file] != nil { self.known[file] = a.map { .ready($0) } ?? .failed }; self.trim(); self.lock.unlock(); self.loaded?()
        }
        return .loading
    }
    func forget(_ file: String) { lock.lock(); known[file] = nil; used.removeAll { $0 == file }; lock.unlock() }
    private func trim() {                                      // lets go of what was used longest ago
        func size(_ f: String) -> Int { if case .ready(let a)? = known[f] { return a.bytes }; return 0 }
        var all = used.reduce(0) { $0 + size($1) }; while all > Self.room, used.count > 1 { let f = used.removeFirst(); all -= size(f); known[f] = nil }
    }
    /// Seconds a frame stays, or nil if this is not a moving picture. Very short times mean "as fast as usual", as in browsers.
    static func delay(_ s: CGImageSource, _ i: Int) -> Double? {
        guard let p = CGImageSourceCopyPropertiesAtIndex(s, i, nil) as? [CFString: Any] else { return nil }
        for (d, a, b) in [(kCGImagePropertyGIFDictionary, kCGImagePropertyGIFUnclampedDelayTime, kCGImagePropertyGIFDelayTime), (kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGUnclampedDelayTime, kCGImagePropertyAPNGDelayTime), (kCGImagePropertyWebPDictionary, kCGImagePropertyWebPUnclampedDelayTime, kCGImagePropertyWebPDelayTime)] {
            if let q = p[d] as? [CFString: Any], let t = (q[a] as? Double) ?? (q[b] as? Double) { return t > 0.011 ? min(t, 60) : 0.1 } }
        return nil
    }
    /// Scaled so that it just covers the screen: one point per pixel for a GIF, three for a photo's sharp preview.
    private static func small(_ i: CGImage, _ k: CGFloat) -> CGImage? {
        let s = max(96 * k / CGFloat(i.width), 160 * k / CGFloat(i.height)), w = min(Int((CGFloat(i.width) * s).rounded()), Int(500 * k)), h = min(Int((CGFloat(i.height) * s).rounded()), Int(500 * k))
        guard let c = CGContext(data: nil, width: max(1, w), height: max(1, h), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        c.interpolationQuality = .high; c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)); return c.makeImage()
    }
    static func load(_ url: URL) -> Art? {
        guard let s = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }; let n = min(CGImageSourceGetCount(s), 3000); guard n > 0 else { return nil }
        var frames = [CGImage](), ends = [Double](), t = 0.0
        if n > 1, delay(s, 0) != nil { for i in 0..<n { t += delay(s, i) ?? 0.1; ends.append(t) } }
        if t == 0 { frames = [CGImageSourceCreateImageAtIndex(s, 0, nil)].compactMap { $0 }.compactMap { small($0, CGFloat(fine)) } }
        else {                                                 // evenly spread moments; more of them than the keyboard can show are of no use
            let m = min(most, max(2, Int((t / 0.12).rounded(.up)))); var at = 0, last: (Int, CGImage)?
            for j in 0..<m {
                let moment = (Double(j) + 0.5) / Double(m) * t; while at < n - 1, ends[at] <= moment { at += 1 }
                if last?.0 != at { autoreleasepool { if let i = CGImageSourceCreateImageAtIndex(s, at, nil), let k = small(i, 1) { last = (at, k) } } }
                if let l = last { frames.append(l.1) }
            }
        }
        guard let first = frames.first else { return nil }; return Art(frames: frames, length: t, soft: soften(first))
    }
}
