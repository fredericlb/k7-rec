import Testing
@testable import RehearsalTraining

@Suite struct ChordTests {
    @Test func chordsAreSpelledTheWayTheyAreNamed() {
        let aug = Chords.chord(root: .c, accidental: 0, quality: .augmented, clef: .treble)!
        #expect(aug.pitches.map { "\($0.letter.name)\(accidentalText($0.accidental))" } == ["C", "E", "G#"])
        let dim = Chords.chord(root: .b, accidental: 0, quality: .diminished, clef: .treble)!
        #expect(dim.pitches.map { "\($0.letter.name)\(accidentalText($0.accidental))" } == ["B", "D", "F"])
        #expect(aug.symbol == "Caug" && Chords.chord(root: .e, accidental: -1, quality: .minorSeventh, clef: .bass)!.symbol == "Ebm7")
    }

    @Test func doubleAccidentalsAreNeverDealt() {
        #expect(Chords.chord(root: .g, accidental: 1, quality: .augmented, clef: .treble) == nil)
        let rng = seeded()
        let rules = ChordRules.level(30)
        for _ in 0..<300 {
            let chord = ChordDealer().random(rules, clef: .treble, rng: rng)
            #expect(chord.pitches.allSatisfy { abs($0.accidental) <= 1 })
        }
    }

    @Test func inversionsPutTheRequestedToneInTheBass() {
        let first = Chords.chord(root: .c, accidental: 0, quality: .major, clef: .treble, voicing: Voicing(bass: 1))!
        #expect(first.pitches.first?.letter == .e)
        #expect(first.pitchClasses == [0, 4, 7])
    }

    @Test func everyChordFitsTheStaff() {
        let rng = seeded()
        for level in [0, 5, 10, 24] {
            for clef in Clef.allCases {
                for _ in 0..<100 {
                    let chord = ChordDealer().random(ChordRules.level(level), clef: clef, rng: rng)
                    #expect(chord.pitches.allSatisfy { (StaffRange.min...StaffRange.max).contains($0.offset(in: clef)) })
                }
            }
        }
    }

    @Test func levelsUnlockQualitiesRootsAndVoicings() {
        #expect(ChordRules.level(0) == ChordRules(qualities: [.major, .minor], alteredRoots: false, voicing: .root))
        #expect(ChordRules.level(2).alteredRoots)
        #expect(ChordRules.level(3).qualities.contains(.augmented))
        #expect(ChordRules.level(5).voicing == .inversion && ChordRules.level(10).voicing == .any)
        #expect(ChordRules.level(24).qualities.count == ChordQuality.allCases.count)
    }

    @Test func answersMatchByNameNotByVoicing() {
        let chord = Chords.chord(root: .f, accidental: 1, quality: .minor, clef: .bass, voicing: Voicing(bass: 2))!
        #expect(ChordAnswer(letter: .f, accidental: 1, quality: .minor).matches(chord))
        #expect(!ChordAnswer(letter: .f, accidental: 0, quality: .minor).matches(chord))
        #expect(!ChordAnswer(letter: .f, accidental: 1, quality: .major).matches(chord))
    }

    @Test func aChordDrillRunsLikeANoteDrill() {
        var drill = Drill(dealer: ChordDealer())
        drill.start(rng: seeded())
        #expect(drill.group?.items.count == ChordDealer.groupSize)
        for _ in 0..<ChordDealer.groupSize { drill.answer(correct: true) }
        #expect(drill.feedback == .clear)
    }
}
