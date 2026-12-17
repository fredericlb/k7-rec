// Ear training: a note is played and shown, a second one is played and hidden, and the player says how many
// semitones apart they are. The second is always above the first, 1 to 12 semitones up.
import Foundation

public enum Ear {
    public static let minSemitones = 1, maxSemitones = 12
    /// The first note stays in C3...C5, so the second never leaves the piano.
    public static let lowMidi = 48, highMidi = 72
    /// Wins in a row that make a level, and levels per step of the answer count.
    public static let streakPerLevel = 3, levelsPerStep = 5

    /// 2 answers up to level 4, 4 from level 5, 6 from level 10, and so on up to 12.
    public static func optionCount(level: Int) -> Int { min(maxSemitones, 2 * (1 + level / levelsPerStep)) }

    private static let names = [1: "Min. 2nd", 2: "Maj. 2nd", 3: "Min. 3rd", 4: "Maj. 3rd", 5: "Perf. 4th", 6: "Aug. 4th",
                                7: "Perf. 5th", 8: "Aug. 5th", 9: "Maj. 6th", 10: "Min. 7th", 11: "Maj. 7th", 12: "Octave"]
    public static func intervalName(_ semitones: Int) -> String { names[semitones] ?? "\(semitones) st" }

    private static let sharps = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
    /// "C4" for middle C (MIDI 60), black keys written as sharps.
    public static func noteName(_ midi: Int) -> String { "\(sharps[((midi % 12) + 12) % 12])\(midi / 12 - 1)" }
}

public struct EarRound: Equatable, Sendable {
    /// The visible note, and the hidden one `semitones` above it.
    public let root: Int
    public let target: Int
    public let semitones: Int
    /// The possible answers, ascending; one is right.
    public let options: [Int]

    private static func int(_ rng: Rng, _ low: Int, _ high: Int) -> Int { low + min(high - low, Int(rng() * Double(high - low + 1))) }

    /// A fresh round; `avoid` keeps the same interval from coming twice running.
    public static func build(level: Int, avoid: Int? = nil, rng: Rng = systemRng) -> EarRound {
        var semitones = int(rng, Ear.minSemitones, Ear.maxSemitones)
        for _ in 0..<20 where semitones == avoid { semitones = int(rng, Ear.minSemitones, Ear.maxSemitones) }
        let root = int(rng, Ear.lowMidi, Ear.highMidi)
        var pool = (Ear.minSemitones...Ear.maxSemitones).filter { $0 != semitones }
        var options = [semitones]
        while options.count < Ear.optionCount(level: level), !pool.isEmpty { options.append(pool.remove(at: int(rng, 0, pool.count - 1))) }
        return EarRound(root: root, target: root + semitones, semitones: semitones, options: options.sorted())
    }
}

public struct EarProgress: Equatable, Sendable {
    public var level = 1
    /// Wins in a row towards the next level.
    public var streak = 0
    public init(level: Int = 1, streak: Int = 0) { (self.level, self.streak) = (level, streak) }

    /// A win extends the streak, three in a row make a level; a miss resets the streak.
    public func advanced(correct: Bool) -> EarProgress {
        guard correct else { return EarProgress(level: level, streak: 0) }
        return streak + 1 >= Ear.streakPerLevel ? EarProgress(level: level + 1, streak: 0) : EarProgress(level: level, streak: streak + 1)
    }
}

public extension Ear {
    /// A MIDI key as it is written: black keys are the sharp of the natural below, and C3...B3 read in the bass clef.
    static func staffPitch(_ midi: Int) -> (pitch: StaffPitch, clef: Clef) {
        let pc = ((midi % 12) + 12) % 12
        let natural = [0, 0, 1, 1, 2, 3, 3, 4, 4, 5, 5, 6][pc]
        let sharp = [1, 3, 6, 8, 10].contains(pc) ? 1 : 0
        return (StaffPitch(Letter(rawValue: natural) ?? .c, sharp, octave: midi / 12 - 1), midi < 60 ? .bass : .treble)
    }
}
