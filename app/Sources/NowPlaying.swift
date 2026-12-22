import Foundation
import ImageIO

struct Track {
    var title = "", artist = "", album = "", app = "", art: CGImage?
    var duration = 0.0, elapsed = 0.0, at = 0.0, rate = 0.0     // `elapsed` seconds were played at the moment `at`
    var playing = false                                         // what macOS says
    private func raw(_ now: Double) -> Double { max(0, elapsed + (playing ? max(0, now - at) * rate : 0)) }
    func position(_ now: Double) -> Double { duration > 0 ? min(raw(now), duration) : raw(now) }
    /// Some players still say "playing" after the end, so the clock decides too.
    func active(_ now: Double) -> Bool { playing && (duration <= 0 || raw(now) < duration + 3) }
    func same(_ o: Track) -> Bool { title == o.title && artist == o.artist && album == o.album && app == o.app }

    init?(json: Data) {
        guard let o = try? JSONSerialization.jsonObject(with: json) as? [String: Any], let t = o["Title"] as? String, !t.isEmpty else { return nil }
        func n(_ k: String) -> Double { let v = (o[k] as? NSNumber)?.doubleValue ?? 0; return v.isFinite ? v : 0 }; func s(_ k: String) -> String { o[k] as? String ?? "" }
        title = t; artist = s("Artist"); album = s("Album"); app = s("App"); duration = n("Duration"); elapsed = n("ElapsedTime"); at = n("At"); rate = n("PlaybackRate"); playing = o["Playing"] as? Bool ?? false && rate > 0
        if let d = Data(base64Encoded: s("Art")), let i = CGImageSourceCreateWithData(d as CFData, nil) { art = CGImageSourceCreateImageAtIndex(i, 0, nil) }
    }
    init(title: String, artist: String, duration: Double, elapsed: Double, at: Double, rate: Double, app: String = "", art: CGImage? = nil) {
        self.title = title; self.artist = artist; self.duration = duration; self.elapsed = elapsed; self.at = at; self.rate = rate; self.app = app; self.art = art; playing = rate > 0 }
}

/// Follows what plays on this Mac, in any app that tells macOS about it. The work is done by nowplaying.m.
final class NowPlayingReader {
    private let folder: URL, onChange: (Track?) -> Void, queue = DispatchQueue(label: "nowplaying"); private var process: Process?, rest = Data(), stopped = false
    init(folder: URL, onChange: @escaping (Track?) -> Void) { self.folder = folder; self.onChange = onChange; queue.async { self.start() } }
    private func start() {
        guard !stopped else { return }
        let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/perl"); p.arguments = ["nowplaying.pl", "nowplaying.dylib"].map { folder.appendingPathComponent($0).path }
        p.standardOutput = pipe; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice; rest = Data()
        pipe.fileHandleForReading.readabilityHandler = { h in let d = h.availableData; if d.isEmpty { h.readabilityHandler = nil } else { self.queue.async { self.take(d) } } }
        p.terminationHandler = { _ in self.queue.asyncAfter(deadline: .now() + 5) { self.onChange(nil); self.start() } }
        do { try p.run(); process = p } catch { queue.asyncAfter(deadline: .now() + 30) { self.start() } }
    }
    private func take(_ d: Data) {
        rest += d
        while let i = rest.firstIndex(of: 10) { let line = Data(rest[rest.startIndex..<i]); rest = Data(rest[(i + 1)...]); onChange(Track(json: line)) }
    }
    func stop() { queue.sync { stopped = true; process?.terminate() } }
}
