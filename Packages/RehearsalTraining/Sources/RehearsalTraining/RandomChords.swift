// Random chords: a chord is called out and the player plays it before the clock runs out. Any octave and any
// inversion count; only the set of pitch classes has to match.
import Foundation

public struct ChordPrompt: Equatable, Sendable {
    /// "F#m7" and its spoken quality, "minor 7th".
    public let symbol: String
    public let quality: String
    public let pitchClasses: Set<Int>
    /// Note names for the hint, spelled with the root's own accidentals.
    public let names: [String]

    /// True when the held keys spell exactly the chord.
    public func matches(held: Set<Int>) -> Bool { Set(held.map { (($0 % 12) + 12) % 12 }) == pitchClasses }
}

public enum RandomChords {
    public static let chordsPerLevel = 5
    public static let baseTime: TimeInterval = 3
    public static let timeFactor = 0.95
    public static let firstFourNoteLevel = 5, firstFiveNoteLevel = 10

    struct Root { let name: String; let pc: Int }
    struct Quality { let suffix: String; let label: String; let intervals: [Int] }

    static let roots = [("C", 0), ("C#", 1), ("D", 2), ("Eb", 3), ("E", 4), ("F", 5), ("F#", 6), ("G", 7), ("Ab", 8), ("A", 9), ("Bb", 10), ("B", 11)]
        .map { Root(name: $0.0, pc: $0.1) }
    static let qualities = [
        Quality(suffix: "", label: "major", intervals: [0, 4, 7]), Quality(suffix: "m", label: "minor", intervals: [0, 3, 7]),
        Quality(suffix: "7", label: "dominant 7th", intervals: [0, 4, 7, 10]), Quality(suffix: "maj7", label: "major 7th", intervals: [0, 4, 7, 11]),
        Quality(suffix: "m7", label: "minor 7th", intervals: [0, 3, 7, 10]), Quality(suffix: "6", label: "sixth", intervals: [0, 4, 7, 9]),
        Quality(suffix: "m6", label: "minor sixth", intervals: [0, 3, 7, 9]), Quality(suffix: "dim", label: "diminished", intervals: [0, 3, 6]),
        Quality(suffix: "aug", label: "augmented", intervals: [0, 4, 8]), Quality(suffix: "sus2", label: "suspended 2nd", intervals: [0, 2, 7]),
        Quality(suffix: "sus4", label: "suspended 4th", intervals: [0, 5, 7]), Quality(suffix: "9", label: "ninth", intervals: [0, 4, 7, 10, 14]),
        Quality(suffix: "add9", label: "added 9th", intervals: [0, 4, 7, 14]), Quality(suffix: "m7b5", label: "half-diminished", intervals: [0, 3, 6, 10]),
    ]

    private static let sharpNames = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    private static let flatNames = ["C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B"]

    public static func level(correct: Int) -> Int { 1 + correct / chordsPerLevel }
    /// 3 s at level 1, 5% less at every level after.
    public static func timeLimit(level: Int) -> TimeInterval { baseTime * pow(timeFactor, Double(level - 1)) }
    /// Notes in the biggest chord of the level: triads, four-note chords from level 5, five from level 10.
    public static func maxNotes(level: Int) -> Int { level >= firstFiveNoteLevel ? 5 : level >= firstFourNoteLevel ? 4 : 3 }

    static func prompt(_ root: Root, _ quality: Quality) -> ChordPrompt {
        let table = root.name.contains("b") || root.name == "F" ? flatNames : sharpNames
        var classes: [Int] = []
        for interval in quality.intervals where !classes.contains((root.pc + interval) % 12) { classes.append((root.pc + interval) % 12) }
        return ChordPrompt(symbol: root.name + quality.suffix, quality: quality.label, pitchClasses: Set(classes), names: classes.map { table[$0] })
    }

    /// A random chord for the level, never the one on screen.
    public static func random(level: Int = 1, avoid: String? = nil, rng: Rng = systemRng) -> ChordPrompt {
        let allowed = qualities.filter { Set($0.intervals.map { $0 % 12 }).count <= maxNotes(level: level) }
        func draw() -> ChordPrompt { prompt(roots[index(rng, roots.count)], allowed[index(rng, allowed.count)]) }
        var chosen = draw()
        for _ in 0..<20 where chosen.symbol == avoid { chosen = draw() }
        return chosen
    }

    /// The names of the held keys, lowest first: "C E G".
    public static func heldNames(_ held: Set<Int>) -> String { held.sorted().map { sharpNames[(($0 % 12) + 12) % 12] }.joined(separator: " ") }
}
