// What the note drill learns about the player: how often each note was seen and how many misses are not redeemed
// yet, so the weakest notes are dealt more often.
import Foundation

public struct NoteStat: Codable, Equatable, Sendable {
    public var seen = 0
    /// A wrong answer adds one and a right one takes one away, so a note leaves the focus once it is read right again.
    public var wrong = 0
}

public struct NoteStats: Codable, Equatable, Sendable {
    public private(set) var stats: [String: NoteStat] = [:]
    public init() {}

    private static func key(_ ref: NoteRef) -> String { "\(ref.clef.rawValue):\(ref.step)" }

    public mutating func record(_ ref: NoteRef, correct: Bool) {
        var stat = stats[Self.key(ref)] ?? NoteStat()
        stat.seen += 1
        stat.wrong = min(stat.seen, max(0, stat.wrong + (correct ? -1 : 1)))
        stats[Self.key(ref)] = stat
    }

    /// Notes worth drilling: seen often enough to mean something and missed at least once, the worst first.
    public func weakest(limit: Int = 3, minSeen: Int = 2) -> [NoteRef] {
        stats.compactMap { key, stat -> (ref: NoteRef, accuracy: Double, wrong: Int)? in
            let parts = key.split(separator: ":")
            guard stat.wrong > 0, stat.seen >= minSeen, parts.count == 2, let clef = Clef(rawValue: String(parts[0])), let step = Int(parts[1]) else { return nil }
            return (NoteRef(clef: clef, step: step), Double(stat.seen - stat.wrong) / Double(stat.seen), stat.wrong)
        }
        .sorted { ($0.accuracy, -$0.wrong, $0.ref.step) < ($1.accuracy, -$1.wrong, $1.ref.step) }
        .prefix(limit).map(\.ref)
    }
}
