// Keeps the keyboard's screen in step with a picture: connects, starts and ends live drawing, and recovers from unplugging and sleep.
import Foundation

enum KeyboardState: Equatable {
    case resting                                               // nothing to show: the screen has its own picture
    case showing
    case waiting(String)                                       // tries again by itself
    case stopped(String)                                       // needs the user: see `retry`
}

/// Used from one thread only.
final class KeyboardScreen {
    /// Seconds the keyboard gets after the Mac wakes up. Its screen may restart then, and must not get a page before live drawing has begun again.
    static let wakeUp = 3.0
    private let connect: () throws -> Link; private var link: Link?, screen: LiveScreen?, nextTry = 0.0, lastCheck = 0, slept = 0, asleep = false
    private var silent: LiveScreen?, askAt = 0.0, giveUp = 0.0, revived = [Double]()      // a screen that stopped answering
    private(set) var state = KeyboardState.resting
    private(set) var note = ""                                 // about the last failure, for the log
    init(connect: @escaping () throws -> Link) { self.connect = connect }

    /// Call several times a second. nil gives the screen back to the keyboard. `now` is in seconds. While the Mac is `asleep` nothing is sent.
    func update(_ p: Picture?, now: Double, asleep: Bool = false) {
        if asleep { if !self.asleep { rest(); silent = nil; self.asleep = true }; return }
        if self.asleep { self.asleep = false; nextTry = now + Self.wakeUp }
        if case .stopped = state { listen(now); return }
        guard let p else { rest(); return }
        do {
            if screen == nil {
                guard now >= nextTry else { return }
                do { link = try connect() } catch let f as Failure { link = nil; throw Failure(f.text, waiting: true) }
                let s = LiveScreen(link!); slept = link!.slept(); try s.begin(); screen = s; lastCheck = link!.now()
            }
            // After a sleep, even one of a moment that nobody was told about, the screen may have restarted. It would then store
            // pages as a picture and hang (a white bar), or it has lost what is not sent again. Asking for its version does not show that.
            guard abs(link!.slept() - slept) < 20 else { drop(now, Self.wakeUp); state = .waiting("Waking up"); return }
            try screen!.show(p); state = .showing
            // Pages are never confirmed, so ask now and then whether the screen is alive.
            if link!.now() - lastCheck > 30_000 {
                do { try screen!.check() } catch let f as Failure where !f.waiting { silent = screen; askAt = now + 8; giveUp = now + 120; note = "last answer \(screen!.lastAnswer.prefix(8))"; throw f }
                lastCheck = link!.now()
            }
        } catch let f as Failure {
            drop(now, 3)
            // Lost or missing keyboard: wait for it. A screen that stopped answering or has other firmware: do not start live
            // drawing again, because that might be what froze it. See `listen` for the exception.
            state = f.waiting ? .waiting(f.text) : .stopped(f.text)
        } catch { drop(now, 3); state = .waiting("\(error)") }
    }
    private func drop(_ now: Double, _ pause: Double) { link = nil; screen = nil; nextTry = now + pause }
    /// A frozen screen answers again only after unplugging, and that ends this connection. So one that answers on the same connection was not
    /// frozen, and drawing may go on: three times an hour at most. Questions change nothing on the keyboard.
    private func listen(_ now: Double) {
        guard let s = silent, now >= askAt else { return }
        askAt = now + 8; revived.removeAll { now - $0 > 3600 }
        guard now < giveUp, revived.count < 3, let one = try? s.answers(within: 200) else { silent = nil; return }
        if one, (try? s.answers(within: 200)) == true { silent = nil; revived.append(now); nextTry = now; state = .waiting("Starting again") }
    }
    func rest() {
        if let s = screen { try? s.end(); nextTry = 0 }
        screen = nil; link = nil; if case .stopped = state { return }; state = .resting
    }
    func retry() { if case .stopped = state { state = .resting; nextTry = 0; silent = nil } }
}
