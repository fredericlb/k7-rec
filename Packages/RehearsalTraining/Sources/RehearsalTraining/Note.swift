// The note model of the reading drills: a natural note is a letter and an octave, counted as one diatonic step.
// Choices in docs/training.md.
import Foundation

/// Draws a number in 0..<1; the drills take one so a test can deal a known hand.
public typealias Rng = @Sendable () -> Double

public let systemRng: Rng = { Double.random(in: 0..<1) }

/// A uniform index into `count` items from a 0..<1 draw, never out of range.
func index(_ rng: Rng, _ count: Int) -> Int { min(count - 1, max(0, Int(rng() * Double(count)))) }

public enum Letter: Int, CaseIterable, Sendable, Codable {
    case c, d, e, f, g, a, b

    public var name: String { ["C", "D", "E", "F", "G", "A", "B"][rawValue] }
    /// Semitones above C inside an octave.
    public var semitone: Int { [0, 2, 4, 5, 7, 9, 11][rawValue] }
}

public enum Clef: String, CaseIterable, Sendable, Codable {
    case treble, bass

    /// Diatonic step of the bottom staff line: E4 in treble, G2 in bass.
    public var bottomLineStep: Int { self == .treble ? 4 * 7 + 2 : 2 * 7 + 4 }
}

/// Positions from the bottom staff line: 0 is that line, 8 the top one; the drills add six on each side.
public enum StaffRange {
    public static let min = -6, max = 14, top = 8
}

public struct Note: Hashable, Sendable {
    /// `octave * 7 + letter`; C4 is 28.
    public let step: Int
    public init(step: Int) { self.step = step }
    public init(_ letter: Letter, _ octave: Int) { step = octave * 7 + letter.rawValue }

    public var octave: Int { Int((Double(step) / 7).rounded(.down)) }
    public var letter: Letter { Letter(rawValue: step - octave * 7) ?? .c }
    public var midi: Int { (octave + 1) * 12 + letter.semitone }
    public var label: String { "\(letter.name)\(octave)" }

    /// Diatonic distance from the bottom staff line; a step is half a space.
    public func offset(in clef: Clef) -> Int { step - clef.bottomLineStep }
    public func isOutOfStaff(in clef: Clef) -> Bool { offset(in: clef) < 0 || offset(in: clef) > StaffRange.top }

    /// The natural note on a MIDI key, nil on a black key or out of range.
    public init?(midi key: Int) {
        guard (0...127).contains(key), let letter = Letter.allCases.first(where: { $0.semitone == key % 12 }) else { return nil }
        self.init(letter, key / 12 - 1)
    }
}

/// A note the player should see more of: identified by clef and step.
public struct NoteRef: Hashable, Sendable, Codable {
    public let clef: Clef
    public let step: Int
    public init(clef: Clef, step: Int) { (self.clef, self.step) = (clef, step) }
    public var note: Note { Note(step: step) }
}

public let groupSize = 5
let focusClefRate = 0.6
let focusNoteRate = 0.5

private let insideOffsets = Array(0...8)
private let outsideOffsets = Array(-6 ... -1) + Array(9...14)

public func randomNote(_ clef: Clef, outside: Bool = false, rng: Rng = systemRng) -> Note {
    let offsets = outside ? outsideOffsets : insideOffsets
    return Note(step: clef.bottomLineStep + offsets[index(rng, offsets.count)])
}

private func pickClef(_ rng: Rng, _ focus: [NoteRef]) -> Clef {
    if !focus.isEmpty, rng() < focusClefRate { return focus[index(rng, focus.count)].clef }
    return rng() < 0.5 ? .treble : .bass
}

private func pickNote(_ rng: Rng, _ clef: Clef, outside: Bool, _ focused: [NoteRef]) -> Note {
    let eligible = focused.filter { $0.note.isOutOfStaff(in: clef) == outside }
    if !eligible.isEmpty, rng() < focusNoteRate { return eligible[index(rng, eligible.count)].note }
    return randomNote(clef, outside: outside, rng: rng)
}

/// An exact quota of ledger slots, picked at random so the player cannot tell where they land.
private func ledgerSlots(_ count: Int, _ rng: Rng) -> Set<Int> {
    var slots = Array(0..<groupSize)
    for i in stride(from: slots.count - 1, to: 0, by: -1) { slots.swapAt(i, min(i, Int(rng() * Double(i + 1)))) }
    return Set(slots.prefix(max(0, min(groupSize, count))))
}

/// One round: a clef and five notes, exactly `ledgerNotes` of them outside the staff; the focus notes come more often.
public func randomGroup(ledgerNotes: Int = 0, focus: [NoteRef] = [], rng: Rng = systemRng) -> (clef: Clef, notes: [Note]) {
    let clef = pickClef(rng, focus)
    let focused = focus.filter { $0.clef == clef }
    let ledger = ledgerSlots(ledgerNotes, rng)
    var notes: [Note] = []
    for i in 0..<groupSize {
        var note = pickNote(rng, clef, outside: ledger.contains(i), focused)
        for _ in 0..<8 where notes.last?.step == note.step { note = pickNote(rng, clef, outside: ledger.contains(i), focused) }
        notes.append(note)
    }
    return (clef, notes)
}
