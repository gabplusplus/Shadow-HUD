// The focus timer: some minutes of work, then a break.
import Foundation

struct Focus: Equatable {
    enum Phase: Equatable { case work, rest, over }
    var start: Double, work = 1500.0, rest = 300.0
    func phase(_ now: Double) -> Phase { now < start + work ? .work : now < start + work + rest ? .rest : .over }
    /// When the current part ends.
    func end(_ now: Double) -> Double { phase(now) == .work ? start + work : start + work + rest }
}

/// A timer to choose from, in minutes. A break of 0 means none.
struct FocusPlan: Codable, Hashable {
    static let works = 1...180, rests = 0...60, most = 11, standard = [FocusPlan(work: 25, rest: 5), FocusPlan(work: 50, rest: 10)]
    var work: Int, rest: Int
    var valid: Bool { Self.works.contains(work) && Self.rests.contains(rest) }
    var short: String { rest > 0 ? "\(work) / \(rest)" : "\(work)" }
    var text: String { "\(work) min, " + (rest > 0 ? "then a \(rest) min break" : "no break") }
    func begin(_ now: Double) -> Focus { Focus(start: now, work: Double(work * 60), rest: Double(rest * 60)) }
    static func list(_ d: Data?) -> [FocusPlan] { let l = d.flatMap { try? JSONDecoder().decode([FocusPlan].self, from: $0) }?.filter(\.valid) ?? []; return l.isEmpty ? standard : Array(l.prefix(most)) }
}
