import Testing
@testable import RehearsalTraining

@Suite struct DrillTests {
    private func started() -> Drill<NoteDealer> {
        var drill = Drill(dealer: NoteDealer())
        drill.start(rng: seeded())
        return drill
    }

    @Test func levelsTightenTheClockAndAddLedgerNotes() {
        #expect(Drilling.rules(level: 0) == DrillLevel(level: 0, groupTime: 8, ledgerNotes: 0))
        #expect(Drilling.rules(level: 2).ledgerNotes == 1)
        #expect(Drilling.rules(level: 7).ledgerNotes == 3)
        #expect(Drilling.rules(level: 17).groupTime == 5.3)
        #expect(Drilling.rules(level: 500).groupTime == Drilling.minGroupTime)
    }

    @Test func rightAnswersClearTheGroupThenDealAnother() {
        var drill = started()
        #expect(drill.phase == .playing)
        for _ in 0..<groupSize { drill.answer(correct: true) }
        #expect(drill.found == groupSize)
        #expect(drill.phase == .reveal && drill.feedback == .clear)
        drill.tick(1, rng: seeded())
        #expect(drill.phase == .playing && drill.groupNumber == 2 && drill.index == 0)
    }

    @Test func fiveClearedGroupsMakeALevel() {
        var drill = started()
        for _ in 0..<Drilling.groupsPerLevel {
            for _ in 0..<groupSize { drill.answer(correct: true) }
            drill.tick(1, rng: seeded())
        }
        #expect(drill.level == 1 && drill.clearsInLevel == 0)
    }

    @Test func aMissOpensAnUntimedCorrectionThatSpendsALife() {
        var drill = started()
        let expected = drill.current!.answerLabel
        drill.answer(correct: false, typed: "X")
        #expect(drill.phase == .correction && drill.mistakes == 1)
        #expect(drill.feedback == .wrong(at: 0, expected: expected, typed: "X"))
        drill.tick(60)
        #expect(drill.phase == .correction)
        drill.answer(correct: false)
        #expect(drill.mistakes == 1)
        drill.answer(correct: true)
        #expect(drill.phase == .reveal && drill.feedback == .corrected(expected: expected))
        #expect(drill.reviewQueue.count == 1)
    }

    @Test func threeWrongCorrectionsRevealTheAnswer() {
        var drill = started()
        drill.answer(correct: false)
        for _ in 0..<Drilling.maxCorrectionTries { drill.answer(correct: false) }
        #expect(drill.phase == .reveal)
        if case .wrong = drill.feedback {} else { Issue.record("expected a wrong feedback") }
    }

    @Test func theClockRunningOutIsAMiss() {
        var drill = started()
        drill.tick(8.5)
        #expect(drill.phase == .correction && drill.mistakes == 1)
        if case .timeout(0, _) = drill.feedback {} else { Issue.record("expected a timeout") }
    }

    @Test func fiveMissesEndTheRunWithoutACorrectionOnTheLast() {
        var drill = started()
        for life in 1...Drilling.maxMistakes {
            drill.answer(correct: false)
            if life < Drilling.maxMistakes {
                #expect(drill.phase == .correction)
                drill.answer(correct: true)
                drill.tick(2, rng: seeded())
            }
        }
        #expect(drill.phase == .reveal && drill.mistakes == Drilling.maxMistakes)
        drill.tick(2)
        #expect(drill.phase == .over)
    }

    @Test func missedNotesComeBackInTheNextGroups() {
        var drill = started()
        let missed = drill.current!.ref
        drill.answer(correct: false)
        drill.answer(correct: true)
        var seen = false
        for _ in 0..<40 where !seen {
            drill.tick(2, rng: seeded(UInt64.random(in: 1...999)))
            seen = drill.group?.items.contains { $0.ref == missed } ?? false
            if drill.phase == .playing { for _ in 0..<groupSize { drill.answer(correct: true) } }
        }
        #expect(seen)
    }

    @Test func restartKeepsTheFocusAndDropsTheRest() {
        var drill = started()
        drill.focus = [NoteRef(clef: .bass, step: 20)]
        drill.answer(correct: false)
        drill.start(rng: seeded())
        #expect(drill.mistakes == 0 && drill.found == 0 && drill.focus.count == 1)
    }
}
