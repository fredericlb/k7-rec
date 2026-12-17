import Testing
@testable import RehearsalTraining

@Suite struct EarAndRandomTests {
    @Test func theAnswerCountGrowsWithTheLevel() {
        #expect([1, 4, 5, 9, 10, 14, 15, 20, 40].map { Ear.optionCount(level: $0) } == [2, 2, 4, 4, 6, 6, 8, 10, 12])
    }

    @Test func roundsHoldTheRightAnswerOnceAndAscending() {
        let rng = seeded()
        for level in [1, 5, 10, 25] {
            for _ in 0..<200 {
                let round = EarRound.build(level: level, rng: rng)
                #expect(round.options.contains(round.semitones))
                #expect(round.options.count == Ear.optionCount(level: level) && Set(round.options).count == round.options.count)
                #expect(round.options == round.options.sorted())
                #expect(round.target - round.root == round.semitones && (1...12).contains(round.semitones))
                #expect((Ear.lowMidi...Ear.highMidi).contains(round.root))
            }
        }
    }

    @Test func theSameIntervalIsNotAskedTwiceRunning() {
        let rng = seeded()
        for _ in 0..<200 { #expect(EarRound.build(level: 1, avoid: 7, rng: rng).semitones != 7) }
    }

    @Test func threeWinsInARowMakeALevelAndAMissResets() {
        var p = EarProgress()
        p = p.advanced(correct: true).advanced(correct: true)
        #expect(p == EarProgress(level: 1, streak: 2))
        #expect(p.advanced(correct: false) == EarProgress(level: 1, streak: 0))
        #expect(p.advanced(correct: true) == EarProgress(level: 2, streak: 0))
    }

    @Test func intervalsAndNotesHaveNames() {
        #expect((1...12).allSatisfy { !Ear.intervalName($0).hasSuffix("st") })
        #expect(Ear.intervalName(8) == "Aug. 5th")
        #expect(Ear.noteName(60) == "C4" && Ear.noteName(61) == "C#4" && Ear.noteName(48) == "C3")
    }

    @Test func randomChordsGrowWithTheLevel() {
        #expect(RandomChords.level(correct: 0) == 1 && RandomChords.level(correct: 5) == 2)
        #expect(RandomChords.timeLimit(level: 1) == 3)
        #expect(abs(RandomChords.timeLimit(level: 3) - 3 * 0.95 * 0.95) < 1e-9)
        let rng = seeded()
        for _ in 0..<300 { #expect(RandomChords.random(level: 1, rng: rng).pitchClasses.count == 3) }
        #expect((0..<400).contains { _ in RandomChords.random(level: 10, rng: rng).pitchClasses.count == 5 })
    }

    @Test func anyOctaveAndInversionPlaysAChord() {
        let c = RandomChords.prompt(RandomChords.roots[0], RandomChords.qualities[0])
        #expect(c.symbol == "C" && c.matches(held: [60, 64, 67]) && c.matches(held: [52, 67, 72, 76]))
        #expect(!c.matches(held: [60, 64]) && !c.matches(held: [60, 64, 67, 70]))
        #expect(RandomChords.heldNames([67, 60, 64]) == "C E G")
        let f = RandomChords.prompt(RandomChords.roots[5], RandomChords.qualities[1])
        #expect(f.names == ["F", "Ab", "C"])
    }
}
