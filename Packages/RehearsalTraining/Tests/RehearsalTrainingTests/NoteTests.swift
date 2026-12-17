import Testing
@testable import RehearsalTraining

@Suite struct NoteTests {
    @Test func stepsAndMidi() {
        #expect(Note(.c, 4).step == 28)
        #expect(Note(.c, 4).midi == 60)
        #expect(Note(step: 30).label == "E4")
        #expect(Note(midi: 61) == nil)
        #expect(Note(midi: 69) == Note(.a, 4))
    }

    @Test func staffPositions() {
        #expect(Note(.e, 4).offset(in: .treble) == 0)
        #expect(Note(.f, 5).offset(in: .treble) == StaffRange.top)
        #expect(Note(.g, 2).offset(in: .bass) == 0)
        #expect(Note(.c, 4).isOutOfStaff(in: .treble))
        #expect(!Note(.b, 4).isOutOfStaff(in: .treble))
    }

    @Test func groupsKeepTheirLedgerQuotaAndStayInRange() {
        let rng = seeded()
        for quota in 0...3 {
            for _ in 0..<100 {
                let group = randomGroup(ledgerNotes: quota, rng: rng)
                #expect(group.notes.count == groupSize)
                #expect(group.notes.filter { $0.isOutOfStaff(in: group.clef) }.count == quota)
                #expect(group.notes.allSatisfy { (StaffRange.min...StaffRange.max).contains($0.offset(in: group.clef)) })
            }
        }
    }

    @Test func focusNotesComeMoreOften() {
        let focus = [NoteRef(clef: .treble, step: Note(.d, 5).step)]
        let rng = seeded()
        let hits = (0..<400).map { _ in randomGroup(focus: focus, rng: rng).notes.filter { $0.step == focus[0].step }.count }.reduce(0, +)
        let plain = (0..<400).map { _ in randomGroup(rng: rng).notes.filter { $0.step == focus[0].step }.count }.reduce(0, +)
        #expect(hits > plain * 2)
    }

    @Test func statsRedeemAMissAndNameTheWeakest() {
        var stats = NoteStats()
        let a = NoteRef(clef: .treble, step: 30), b = NoteRef(clef: .bass, step: 20)
        stats.record(a, correct: false); stats.record(a, correct: false)
        stats.record(b, correct: false); stats.record(b, correct: true)
        #expect(stats.weakest() == [a])
        stats.record(a, correct: true); stats.record(a, correct: true)
        #expect(stats.weakest().isEmpty)
    }
}
