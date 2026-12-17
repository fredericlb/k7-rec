import Testing
@testable import RehearsalTraining

@Suite struct MIDIPlayTests {
    @Test func keysCountTogetherInsideTheWindowAndFallOutAfterIt() {
        var keys = RollingKeys()
        #expect(keys.press(60, at: 0) == [60])
        #expect(keys.press(64, at: 0.5) == [60, 64])
        #expect(keys.press(67, at: 1.0) == [64, 67])
        #expect(keys.press(64, at: 1.1) == [67, 64])
        keys.clear()
        #expect(keys.press(60, at: 1.2) == [60])
    }

    @Test func aChordIsJudgedByItsNotesWhateverTheOctaveAndOrder() {
        let chord = Chords.chord(root: .c, accidental: 0, quality: .major, clef: .treble)!
        #expect(chord.judge(keys: [60, 64, 67]) == .correct)
        #expect(chord.judge(keys: [79, 52, 60]) == .correct)
        #expect(chord.judge(keys: [60, 64]) == .incomplete)
        #expect(chord.judge(keys: [60, 63, 67]) == .wrong(played: "C D# G"))
    }

    @Test func aNoteNeedsItsOctaveAndBlackKeysAreNotNotes() {
        let g3 = Note(.g, 3)
        #expect(Note.isRight(key: 55, for: g3) == true)
        #expect(Note.isRight(key: 67, for: g3) == false)
        #expect(Note.isRight(key: 56, for: g3) == nil)
    }
}
