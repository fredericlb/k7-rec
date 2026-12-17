// Chords as they are written on a staff: pitches that carry a letter, an accidental and an octave, spelled the way a
// chord is named (Caug is C-E-G#, never C-E-Ab), their voicings and the levels that decide what may be dealt.
import Foundation

public enum ChordQuality: String, CaseIterable, Sendable, Codable {
    case major, minor, augmented, diminished, sus2, sus4, seventh, minorSeventh, ninth, thirteenth

    /// Semitones above the root.
    var intervals: [Int] {
        switch self {
        case .major: [0, 4, 7]
        case .minor: [0, 3, 7]
        case .augmented: [0, 4, 8]
        case .diminished: [0, 3, 6]
        case .sus2: [0, 2, 7]
        case .sus4: [0, 5, 7]
        case .seventh: [0, 4, 7, 10]
        case .minorSeventh: [0, 3, 7, 10]
        case .ninth: [0, 4, 7, 10, 14]
        case .thirteenth: [0, 4, 7, 10, 14, 21]
        }
    }

    /// Diatonic steps above the root letter.
    var degrees: [Int] {
        switch self {
        case .sus2: [0, 1, 4]
        case .sus4: [0, 3, 4]
        case .seventh, .minorSeventh: [0, 2, 4, 6]
        case .ninth: [0, 2, 4, 6, 8]
        case .thirteenth: [0, 2, 4, 6, 8, 12]
        default: [0, 2, 4]
        }
    }

    /// What follows the root in a chord name: C, Cm, Caug, Cdim, Csus2, Csus4, C7, Cm7, C9, C13.
    public var suffix: String {
        switch self {
        case .major: ""
        case .minor: "m"
        case .augmented: "aug"
        case .diminished: "dim"
        case .sus2: "sus2"
        case .sus4: "sus4"
        case .seventh: "7"
        case .minorSeventh: "m7"
        case .ninth: "9"
        case .thirteenth: "13"
        }
    }

    /// The name on an answer button.
    public var label: String { self == .major ? "maj" : suffix }
}

public struct StaffPitch: Hashable, Sendable {
    public let letter: Letter
    /// -2...2: flat, natural, sharp.
    public let accidental: Int
    public let octave: Int
    public init(_ letter: Letter, _ accidental: Int = 0, octave: Int) { (self.letter, self.accidental, self.octave) = (letter, accidental, octave) }

    public var midi: Int { 12 * (octave + 1) + letter.semitone + accidental }
    public var pitchClass: Int { ((midi % 12) + 12) % 12 }
    public var step: Int { octave * 7 + letter.rawValue }
    public func offset(in clef: Clef) -> Int { step - clef.bottomLineStep }
    public func shifted(octaves: Int) -> StaffPitch { StaffPitch(letter, accidental, octave: octave + octaves) }
}

public func accidentalText(_ accidental: Int) -> String {
    accidental > 0 ? String(repeating: "#", count: accidental) : String(repeating: "b", count: -accidental)
}

public struct Voicing: Equatable, Sendable {
    /// Index of the chord tone in the bass; 0 is root position.
    public let bass: Int
    /// Open voicing: the inner voices an octave higher.
    public let spread: Bool
    public init(bass: Int = 0, spread: Bool = false) { (self.bass, self.spread) = (bass, spread) }
}

public struct StaffChord: DrillItem {
    public let root: StaffPitch
    public let quality: ChordQuality
    public let voicing: Voicing
    /// Pitches as drawn, low to high.
    public let pitches: [StaffPitch]
    public let clef: Clef

    public var symbol: String { "\(root.letter.name)\(accidentalText(root.accidental))\(quality.suffix)" }
    public var ref: ChordRef { ChordRef(clef: clef, letter: root.letter, accidental: root.accidental, quality: quality) }
    public var answerLabel: String { symbol }
    public var pitchClasses: Set<Int> { Set(pitches.map(\.pitchClass)) }
}

/// A chord known by its name only: what the review queue remembers.
public struct ChordRef: Hashable, Sendable {
    public let clef: Clef
    public let letter: Letter
    public let accidental: Int
    public let quality: ChordQuality
}

public enum Chords {
    /// The tone `interval` semitones and `degree` letters above `root`, with the accidental it needs.
    static func spell(root: StaffPitch, interval: Int, degree: Int) -> StaffPitch {
        let at = root.letter.rawValue + degree
        let letter = Letter(rawValue: ((at % 7) + 7) % 7) ?? .c
        let octave = root.octave + Int((Double(at) / 7).rounded(.down))
        let natural = 12 * (octave + 1) + letter.semitone
        return StaffPitch(letter, max(-2, min(2, root.midi + interval - natural)), octave: octave)
    }

    /// True when the spelling would need a double sharp or flat, which no chord is dealt in.
    static func needsDoubleAccidental(root: StaffPitch, quality: ChordQuality) -> Bool {
        zip(quality.intervals, quality.degrees).contains { interval, degree in
            let at = root.letter.rawValue + degree
            let letter = Letter(rawValue: ((at % 7) + 7) % 7) ?? .c
            let octave = root.octave + Int((Double(at) / 7).rounded(.down))
            return abs(root.midi + interval - (12 * (octave + 1) + letter.semitone)) > 1
        }
    }

    /// The chord tones for a root, quality and voicing, low to high.
    static func pitches(root: StaffPitch, quality: ChordQuality, voicing: Voicing) -> [StaffPitch] {
        let tones = zip(quality.intervals, quality.degrees).map { spell(root: root, interval: $0, degree: $1) }
        // An inversion lifts the lowest tones an octave; an open voicing lifts every other inner voice.
        let rotated = tones.enumerated().map { $0 < voicing.bass ? $1.shifted(octaves: 1) : $1 }
        let spread = voicing.spread ? rotated.enumerated().map { $0 > 0 && $0 % 2 == 1 ? $1.shifted(octaves: 1) : $1 } : rotated
        return spread.sorted { $0.midi < $1.midi }
    }

    /// Moves the whole chord by octaves into the playable staff, as near the middle line as it goes.
    static func fit(_ pitches: [StaffPitch], to clef: Clef) -> [StaffPitch]? {
        var best: [StaffPitch]?
        var bestDistance = Double.infinity
        for shift in [0, -1, 1, -2, 2, -3, 3] {
            let moved = pitches.map { $0.shifted(octaves: shift) }
            guard moved.allSatisfy({ (StaffRange.min...StaffRange.max).contains($0.offset(in: clef)) }) else { continue }
            let mean = Double(moved.reduce(0) { $0 + $1.offset(in: clef) }) / Double(max(1, moved.count))
            if abs(mean - 4) < bestDistance { best = moved; bestDistance = abs(mean - 4) }
        }
        return best
    }

    /// The chord named by a root, an accidental and a quality, or nil when it cannot be written without double accidentals.
    public static func chord(root letter: Letter, accidental: Int, quality: ChordQuality, clef: Clef, voicing: Voicing = Voicing()) -> StaffChord? {
        let root = StaffPitch(letter, accidental, octave: clef == .treble ? 4 : 3)
        guard !needsDoubleAccidental(root: root, quality: quality),
              let fitted = fit(pitches(root: root, quality: quality, voicing: voicing), to: clef) else { return nil }
        return StaffChord(root: root, quality: quality, voicing: voicing, pitches: fitted, clef: clef)
    }
}

public enum VoicingStyle: Sendable { case root, inversion, any }

public struct ChordRules: Equatable, Sendable {
    public let qualities: [ChordQuality]
    public let alteredRoots: Bool
    public let voicing: VoicingStyle

    private static let unlocks: [(Int, ChordQuality)] = [
        (3, .augmented), (6, .diminished), (9, .sus2), (12, .sus4), (15, .seventh), (18, .minorSeventh), (21, .ninth), (24, .thirteenth),
    ]
    public static let firstAlteredLevel = 2, firstInversionLevel = 5, firstOpenLevel = 10

    public static func level(_ level: Int) -> ChordRules {
        let safe = max(0, level)
        return ChordRules(
            qualities: [.major, .minor] + unlocks.filter { safe >= $0.0 }.map(\.1),
            alteredRoots: safe >= firstAlteredLevel,
            voicing: safe >= firstOpenLevel ? .any : safe >= firstInversionLevel ? .inversion : .root)
    }
}

public struct ChordDealer: DrillDealer {
    public static let groupSize = 3
    private static let alteredRate = 0.35
    public init() {}

    private func voicing(_ rules: ChordRules, tones: Int, _ rng: Rng) -> Voicing {
        switch rules.voicing {
        case .root: Voicing()
        case .inversion: Voicing(bass: 1 + Int(rng() * Double(max(1, tones - 1))))
        case .any: Voicing(bass: Int(rng() * Double(tones)), spread: rng() < 0.5)
        }
    }

    func random(_ rules: ChordRules, clef: Clef, rng: Rng) -> StaffChord {
        for _ in 0..<24 {
            let quality = rules.qualities[index(rng, rules.qualities.count)]
            let letter = Letter.allCases[index(rng, 7)]
            let accidental = rules.alteredRoots && rng() < Self.alteredRate ? (rng() < 0.5 ? 1 : -1) : 0
            if let chord = Chords.chord(root: letter, accidental: accidental, quality: quality, clef: clef,
                                        voicing: voicing(rules, tones: quality.intervals.count, rng)) { return chord }
        }
        return Chords.chord(root: .c, accidental: 0, quality: .major, clef: clef)!
    }

    public func deal(rules: DrillLevel, review: [ChordRef], focus: [ChordRef], rng: Rng) -> (group: DrillGroup<StaffChord>, review: [ChordRef]) {
        let chordRules = ChordRules.level(rules.level)
        let clef: Clef = rng() < 0.5 ? .treble : .bass
        var chords: [StaffChord] = []
        for _ in 0..<Self.groupSize {
            var chord = random(chordRules, clef: clef, rng: rng)
            for _ in 0..<6 where chords.last?.symbol == chord.symbol { chord = random(chordRules, clef: clef, rng: rng) }
            chords.append(chord)
        }
        // Up to two remembered misses of this clef replace chords of the group, with a fresh voicing.
        var taken: [ChordRef] = []
        var slots = Array(chords.indices)
        for entry in review where taken.count < Drilling.reviewPerGroup && entry.clef == clef {
            guard let slot = slots.first,
                  let again = Chords.chord(root: entry.letter, accidental: entry.accidental, quality: entry.quality, clef: clef,
                                           voicing: voicing(chordRules, tones: entry.quality.intervals.count, rng)) else { continue }
            chords[slot] = again
            slots.removeFirst()
            taken.append(entry)
        }
        return (DrillGroup(clef: clef, items: chords), review.filter { !taken.contains($0) })
    }
}

/// The chord an answer names: a root letter, an accidental and a quality.
public struct ChordAnswer: Equatable, Sendable {
    public let letter: Letter
    public let accidental: Int
    public let quality: ChordQuality
    public init(letter: Letter, accidental: Int, quality: ChordQuality) { (self.letter, self.accidental, self.quality) = (letter, accidental, quality) }

    public var symbol: String { "\(letter.name)\(accidentalText(accidental))\(quality.suffix)" }
    public func matches(_ chord: StaffChord) -> Bool {
        letter == chord.root.letter && accidental == chord.root.accidental && quality == chord.quality
    }
}
