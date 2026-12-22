// The next events from the calendars on this Mac. Their titles go to the keyboard's screen and nowhere else.
import EventKit
import AppKit

struct Event: Equatable {
    static let ahead = 900.0, after = 120.0                    // shown from 15 minutes before the start until 2 minutes after it
    var id = "", title = "", start = 0.0, color = 0x3B82F6
    func near(_ now: Double) -> Bool { now >= start - Self.ahead && now < start + Self.after }
    func minutes(_ now: Double) -> Int { max(0, Int(((start - now) / 60).rounded(.up))) }
}

final class EventReader {
    private let store = EKEventStore(), queue = DispatchQueue(label: "calendar"), onChange: ([Event]) -> Void, timer: DispatchSourceTimer
    private var on = false, last: [Event]?
    init(onChange: @escaping ([Event]) -> Void) {
        self.onChange = onChange; timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 20, leeway: .seconds(2)); timer.setEventHandler { [weak self] in self?.look() }; timer.resume()
    }
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    /// macOS asks the user the first time. `done` runs on the main thread.
    func ask(_ done: @escaping (Bool) -> Void) { store.requestFullAccessToEvents { ok, _ in DispatchQueue.main.async { done(ok) } } }
    func follow(_ on: Bool) { queue.async { self.on = on; self.look() } }
    private func look() {
        var out = [Event]()
        if on, Self.allowed {
            let now = Date(), p = store.predicateForEvents(withStart: now.addingTimeInterval(-Event.after), end: now.addingTimeInterval(Event.ahead + 60), calendars: nil)
            out = store.events(matching: p).filter { e in !e.isAllDay && e.status != .canceled && e.startDate > now.addingTimeInterval(-Event.after) && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined } }
                .map { e in Event(id: "\(e.eventIdentifier ?? e.title ?? "") \(e.startDate.timeIntervalSince1970)", title: e.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Event", start: e.startDate.timeIntervalSince1970, color: Self.color(e.calendar?.cgColor)) }.sorted { $0.start < $1.start }
        }
        if out != last { last = out; onChange(out) }
    }
    private static func color(_ c: CGColor?) -> Int {
        guard let k = c?.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components, k.count >= 3 else { return 0x3B82F6 }
        return k.prefix(3).reduce(0) { $0 << 8 | Int(max(0, min(1, $1)) * 255) }
    }
}
