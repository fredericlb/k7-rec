// Answers played on a MIDI keyboard: the keys of a chord arrive one after the other, so they count together for a short
// window; a note is judged by its key, octave included. Choices in docs/training.md.
import Foundation

/// The keys pressed lately enough to still belong to the chord being played.
public struct RollingKeys: Sendable {
    public static let window: TimeInterval = 0.9
    private var entries: [(key: Int, at: TimeInterval)] = []
    public init() {}

    /// Adds a key at `time` (the run's clock) and returns the keys still inside the window, oldest first.
    @discardableResult public mutating func press(_ key: Int, at time: TimeInterval) -> [Int] {
        entries.removeAll { $0.key == key || time - $0.at > Self.window }
        entries.append((key, time))
        return entries.map(\.key)
    }

    public mutating func clear() { entries = [] }
}

public enum ChordJudgement: Equatable, Sendable {
    case correct
    /// The right number of different notes, but not the chord's: what was played, as note names.
    case wrong(played: String)
    /// Fewer different notes than the chord has: more may follow.
    case incomplete
}

public extension StaffChord {
    /// Any octave and any inversion count; only the pitch classes have to match.
    func judge(keys: [Int]) -> ChordJudgement {
        let played = Set(keys.map { (($0 % 12) + 12) % 12 })
        if played == pitchClasses { return .correct }
        return played.count >= pitchClasses.count ? .wrong(played: Ear.keyNames(keys)) : .incomplete
    }
}

public extension Ear {
    /// The pitch classes of some keys as note names, low to high: "C E G".
    static func keyNames(_ keys: [Int]) -> String {
        Set(keys.map { (($0 % 12) + 12) % 12 }).sorted().map { noteName($0 + 12).dropLast(1) }.joined(separator: " ")
    }
}

public extension Note {
    /// Judges a key against the note on the staff: the same pitch, octave included. Black keys are no natural note.
    static func isRight(key: Int, for note: Note) -> Bool? { Note(midi: key).map { $0 == note } }
}
