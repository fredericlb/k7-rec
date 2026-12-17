// The note drill: five natural notes on a treble or bass staff, named before the group's clock runs out; a miss
// asks for the right note again. Choices in docs/training.md.
import RehearsalTraining
import SwiftUI

struct NoteDrillScreen: View {
    @Environment(AppModel.self) private var model
    @State private var listener = MIDIListener()
    @State private var runner = DrillRunner(dealer: NoteDealer())
    @State private var lastScore: Int?
    @State private var record = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    private var drill: Drill<NoteDealer> { runner.drill }
    private var running: Bool { drill.phase != .idle && drill.phase != .over }

    var body: some View {
        ScrollView {
            VStack(spacing: K7Space.s16) {
                if running, let group = drill.group {
                    ScoreLine(level: drill.level + 1, found: drill.found, lost: drill.mistakes)
                    ClockBar(fraction: drill.phase == .playing ? drill.timeFraction : 1)
                    staff(group)
                    verdict
                    keys
                } else {
                    StartCard(title: "Note drill", text: "Read five notes at a time on a treble or bass staff, before the clock runs out.",
                              best: model.training.best(.notes), score: lastScore, record: record) { begin() }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, metrics.margin).padding(.top, 8).padding(.bottom, K7Space.s64)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .k7Header("Note drill", subtitle: model.headline("Read the staff"))
        .onChange(of: drill.phase) { _, phase in if phase == .over { finish() } }
        .onChange(of: drill.feedback) { _, feedback in if case .timeout = feedback, let item = drill.current { model.training.record(item.ref, correct: false) } }
        .sensoryFeedback(.success, trigger: drill.found)
        .sensoryFeedback(.error, trigger: drill.mistakes)
        .onAppear { listen() }
        .onDisappear { runner.stop(); model.tones.rest(); model.midi.release(owner: listener) }
    }

    private func staff(_ group: DrillGroup<NoteItem>) -> some View {
        let columns = group.items.enumerated().map { i, item in
            let tone: StaffMark.Tone = i < drill.index || (drill.phase == .reveal && drill.feedback == .clear) ? .right
                : i == drill.index ? (drill.phase == .playing ? .current : .wrong) : .plain
            return StaffColumn(id: i, marks: [StaffMark(id: i, offset: item.note.offset(in: group.clef), tone: tone)])
        }
        return StaffView(clef: group.clef, columns: columns, space: metrics.wide ? 15 : 11).padding(.vertical, 4).card()
    }

    @ViewBuilder private var verdict: some View {
        switch drill.feedback {
        case .wrong(_, let expected, let typed) where drill.phase == .correction:
            Verdict(text: "\(typed ?? "") is not it. Play \(expected) to go on.")
        case .timeout(_, let expected) where drill.phase == .correction:
            Verdict(text: "Time's up. Play \(expected) to go on.")
        case .wrong(_, let expected, _), .timeout(_, let expected):
            Verdict(text: "It was \(expected).")
        case .corrected: Verdict(text: "Right, now remember it.", good: true)
        case .clear: Verdict(text: drill.announcesLevel() ? "Level \(drill.level + 1)" : "Clear", good: true)
        case .none: Verdict(text: drill.announcesLevel() ? "Level \(drill.level + 1)" : " ", good: true)
        }
    }

    private var keys: some View {
        HStack(spacing: K7Space.s8) {
            ForEach(Letter.allCases, id: \.self) { letter in
                AnswerKey(label: letter.name) { tap(letter) }
                    .keyboardShortcut(KeyEquivalent(Character(letter.name.lowercased())), modifiers: [])
                    .disabled(!drill.isAnswering)
            }
        }
    }

    private func begin() {
        lastScore = nil
        record = false
        runner.start(focus: model.training.noteStats.weakest())
    }

    private func tap(_ letter: Letter) {
        guard let item = drill.current else { return }
        judge(item, correct: letter == item.note.letter, typed: letter.name, sounding: item.note.midi)
    }

    /// A key on a MIDI keyboard answers with its octave; a black key is no answer.
    private func listen() {
        model.midi.listen(owner: listener) { key, down in
            guard down, let item = drill.current, let right = Note.isRight(key: key, for: item.note) else { return }
            judge(item, correct: right, typed: Note(midi: key)?.label, sounding: key)
        }
    }

    private func judge(_ item: NoteItem, correct: Bool, typed: String?, sounding: Int) {
        guard drill.isAnswering else { return }
        if drill.phase == .playing { model.training.record(item.ref, correct: correct) }
        model.tones.play([sounding], after: 0, length: 0.5)
        runner.answer(correct: correct, typed: typed)
    }

    private func finish() {
        lastScore = drill.found
        record = model.training.submit(drill.found, for: .notes)
    }
}
