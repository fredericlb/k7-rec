import XCTest
import RehearsalTraining
@testable import K7Rec

@MainActor
final class TrainingTests: XCTestCase {
    private func suite() -> UserDefaults {
        let name = "training-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testABestScoreIsKeptOnlyWhenBeatenAndSurvivesARelaunch() {
        let defaults = suite()
        let progress = TrainingProgress(defaults: defaults)
        XCTAssertTrue(progress.submit(12, for: .notes))
        XCTAssertFalse(progress.submit(12, for: .notes))
        XCTAssertFalse(progress.submit(3, for: .notes))
        XCTAssertEqual(TrainingProgress(defaults: defaults).best(.notes), 12)
        XCTAssertEqual(TrainingProgress(defaults: defaults).best(.ear), 0)
    }

    func testTheNoteStatsAreKeptAcrossALaunch() {
        let defaults = suite()
        let progress = TrainingProgress(defaults: defaults)
        let ref = NoteRef(clef: .treble, step: 30)
        progress.record(ref, correct: false)
        progress.record(ref, correct: false)
        XCTAssertEqual(TrainingProgress(defaults: defaults).noteStats.weakest(), [ref])
    }

    func testTheModelCarriesTheFakePianoAndItsOwnProgress() {
        let model = AppModel()
        XCTAssertTrue(model.tones is FakeTonePlayer)
        XCTAssertEqual(model.training.best(.chords), 0)
    }

    func testAChordIsSolvedByTappingItsNotesInAnyOrder() {
        let tones = FakeTonePlayer()
        let session = RandomChordsSession(tones: tones)
        session.start()
        XCTAssertEqual(session.phase, .asking)
        let wrong = (0..<12).first { !session.prompt.pitchClasses.contains($0) }!
        session.toggle(wrong)
        XCTAssertEqual(session.phase, .asking)
        session.toggle(wrong)
        for pc in session.prompt.pitchClasses.sorted(by: >) { session.toggle(pc) }
        XCTAssertEqual(session.phase, .solved)
        XCTAssertEqual(session.count, 1)
        XCTAssertEqual(session.streak, 1)
        session.stop()
        XCTAssertEqual(tones.rested, 1)
    }

    func testTheEarGameSoundsBothNotesAndScoresTheRightInterval() async throws {
        let tones = FakeTonePlayer()
        let session = EarSession(tones: tones)
        session.restart()
        XCTAssertEqual(session.phase, .listening)
        XCTAssertEqual(tones.played.map(\.delay), [0, EarSession.gap])
        try await Task.sleep(for: .seconds(EarSession.gap + 0.3))
        XCTAssertEqual(session.phase, .asking)
        session.answer(session.round!.semitones)
        XCTAssertEqual(session.right, 1)
        XCTAssertEqual(session.phase, .result)
        session.stop()
    }

    func testFiveWrongIntervalsEndTheRun() async throws {
        let session = EarSession(tones: FakeTonePlayer())
        session.restart()
        for _ in 0..<Drilling.maxMistakes {
            try await Task.sleep(for: .seconds(EarSession.gap + 0.3))
            session.answer(session.round!.options.first { $0 != session.round!.semitones }!)
            if session.phase != .over, session.wrong < Drilling.maxMistakes { try await Task.sleep(for: .seconds(EarSession.wrongPause + 0.2)) }
        }
        try await Task.sleep(for: .seconds(EarSession.wrongPause + 0.3))
        XCTAssertEqual(session.phase, .over)
        XCTAssertEqual(session.wrong, Drilling.maxMistakes)
    }

    func testAMIDIChordIsSolvedWhenItsKeysAreDownAnywhereOnTheKeyboard() {
        let session = RandomChordsSession(tones: FakeTonePlayer())
        session.start()
        let keys = session.prompt.pitchClasses.sorted().enumerated().map { 36 + 12 * ($0 % 3) + $1 }
        for key in keys.dropLast() { session.midi(key, down: true) }
        XCTAssertEqual(session.phase, .asking)
        session.midi(keys.last!, down: true)
        XCTAssertEqual(session.phase, .solved)
        session.stop()
    }

    func testTappedAndPlayedKeysAddUpAndAReleasedKeyLeavesTheChord() {
        let session = RandomChordsSession(tones: FakeTonePlayer())
        session.start()
        let notes = session.prompt.pitchClasses.sorted()
        let stray = (0..<12).first { !session.prompt.pitchClasses.contains($0) }!
        session.midi(60 + stray, down: true)
        session.midi(60 + stray, down: false)
        XCTAssertTrue(session.held.isEmpty)
        for pc in notes.dropLast() { session.midi(60 + pc, down: true) }
        XCTAssertEqual(session.held, Set(notes.dropLast()))
        session.toggle(notes.last!)
        XCTAssertEqual(session.phase, .solved)
        session.stop()
    }

    func testTheModelListensToTheFakeKeyboardAndItsHeaderSaysSo() {
        let midi = FakeMIDIKeys()
        let model = AppModel(midi: midi)
        var heard: [Int] = []
        let first = MIDIListener(), second = MIDIListener()
        midi.listen(owner: first) { key, down in if down { heard.append(key) } }
        midi.send(60)
        XCTAssertEqual(heard, [60])
        // A screen that goes away after the next one appeared leaves the next one listening.
        var other: [Int] = []
        midi.listen(owner: second) { key, _ in other.append(key) }
        midi.release(owner: first)
        midi.send(62)
        XCTAssertEqual(other, [62])
        XCTAssertEqual(heard, [60])
        midi.release(owner: second)
        XCTAssertFalse(midi.listening)
        XCTAssertEqual(model.headline("Read"), "Read")
        midi.deviceCount = 1
        XCTAssertEqual(model.headline("Read"), "Read · MIDI keyboard")
    }
}
