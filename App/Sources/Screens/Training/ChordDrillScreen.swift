// The chord drill: three chords written as stacks of notes, named by a root, an accidental and a quality; the quality
// finishes the name and answers it. Choices in docs/training.md.
import RehearsalTraining
import SwiftUI

struct ChordDrillScreen: View {
    @Environment(AppModel.self) private var model
    @State private var listener = MIDIListener()
    @State private var runner = DrillRunner(dealer: ChordDealer())
    @State private var root: Letter?
    @State private var accidental = 0
    @State private var notice = ""
    @State private var keys = RollingKeys()
    @State private var played: [Int] = []
    @State private var lastScore: Int?
    @State private var record = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    private var drill: Drill<ChordDealer> { runner.drill }
    private var running: Bool { drill.phase != .idle && drill.phase != .over }

    var body: some View {
        ScrollView {
            VStack(spacing: K7Space.s16) {
                if running, let group = drill.group {
                    ScoreLine(level: drill.level + 1, found: drill.found, lost: drill.mistakes, foundLabel: "named")
                    ClockBar(fraction: drill.phase == .playing ? drill.timeFraction : 1)
                    staff(group)
                    verdict
                    pad
                } else {
                    StartCard(title: "Chord drill", text: "Name three chords written on the staff: the root, its accidental, then the quality.",
                              best: model.training.best(.chords), score: lastScore, record: record) { begin() }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, metrics.margin).padding(.top, 8).padding(.bottom, K7Space.s64)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .k7Header("Chord drill", subtitle: model.headline("Name the chords"))
        .onChange(of: drill.phase) { _, phase in if phase == .over { finish() } }
        .onChange(of: drill.index) { clearInput() }
        .sensoryFeedback(.success, trigger: drill.found)
        .sensoryFeedback(.error, trigger: drill.mistakes)
        .onAppear { listen() }
        .onDisappear { runner.stop(); model.tones.rest(); model.midi.release(owner: listener) }
    }

    private func staff(_ group: DrillGroup<StaffChord>) -> some View {
        let columns = group.items.enumerated().map { i, chord in
            let tone: StaffMark.Tone = i < drill.index || (drill.phase == .reveal && drill.feedback == .clear) ? .right
                : i == drill.index ? (drill.phase == .playing ? .current : .wrong) : .plain
            let marks = chord.pitches.enumerated().map { j, pitch in
                StaffMark(id: i * 10 + j, offset: pitch.offset(in: group.clef), accidental: pitch.accidental, tone: tone)
            }
            return StaffColumn(id: i, marks: marks)
        }
        return StaffView(clef: group.clef, columns: columns, space: metrics.wide ? 15 : 11).padding(.vertical, 4).card()
    }

    @ViewBuilder private var verdict: some View {
        if !notice.isEmpty { Verdict(text: notice) } else {
            switch drill.feedback {
            case .wrong(_, let expected, let typed) where drill.phase == .correction:
                Verdict(text: "\(typed ?? "") is not it. Name \(expected) to go on.")
            case .timeout(_, let expected) where drill.phase == .correction:
                Verdict(text: "Time's up. Name \(expected) to go on.")
            case .wrong(_, let expected, _), .timeout(_, let expected): Verdict(text: "It was \(expected).")
            case .corrected: Verdict(text: "Right, now remember it.", good: true)
            case .clear: Verdict(text: drill.announcesLevel() ? "Level \(drill.level + 1)" : "Clear", good: true)
            case .none: Verdict(text: pending.isEmpty ? (drill.announcesLevel() ? "Level \(drill.level + 1)" : " ") : pending, good: true)
            }
        }
    }

    /// The name being built: a root and its accidental.
    private var pending: String { root.map { $0.name + accidentalText(accidental) } ?? Ear.keyNames(played) }

    private var pad: some View {
        VStack(spacing: K7Space.s8) {
            HStack(spacing: K7Space.s8) {
                ForEach(Letter.allCases, id: \.self) { letter in
                    AnswerKey(label: letter.name, on: root == letter) { root = letter; notice = "" }
                        .keyboardShortcut(KeyEquivalent(Character(letter.name.lowercased())), modifiers: [])
                }
            }
            HStack(spacing: K7Space.s8) {
                AnswerKey(label: "♭", on: accidental == -1) { accidental = accidental == -1 ? 0 : -1 }.accessibilityLabel("Flat")
                AnswerKey(label: "♯", on: accidental == 1) { accidental = accidental == 1 ? 0 : 1 }.accessibilityLabel("Sharp")
            }
            let qualities = ChordQuality.allCases
            let columns = Array(repeating: GridItem(.flexible(), spacing: K7Space.s8), count: 5)
            LazyVGrid(columns: columns, spacing: K7Space.s8) {
                ForEach(qualities, id: \.self) { quality in AnswerKey(label: quality.label) { answer(quality) } }
            }
        }
        .disabled(!drill.isAnswering)
    }

    private func answer(_ quality: ChordQuality) {
        guard let root else { notice = "Pick a root first"; return }
        guard let chord = drill.current else { return }
        let answer = ChordAnswer(letter: root, accidental: accidental, quality: quality)
        model.tones.play(chord.pitches.map(\.midi), after: 0, length: 0.8)
        runner.answer(correct: answer.matches(chord), typed: answer.symbol)
        clearInput()
    }

    private func clearInput() { root = nil; accidental = 0; notice = ""; played = []; keys.clear() }

    /// The keys of a chord come one after the other: the ones inside a short window are judged together.
    private func listen() {
        model.midi.listen(owner: listener) { key, down in
            guard down, drill.isAnswering, let chord = drill.current else { return }
            model.tones.play([key], after: 0, length: 0.6)
            played = keys.press(key, at: drill.elapsed)
            switch chord.judge(keys: played) {
            case .correct: runner.answer(correct: true); clearInput()
            case .wrong(let names): runner.answer(correct: false, typed: names); clearInput()
            case .incomplete: break
            }
        }
    }

    private func begin() {
        lastScore = nil
        record = false
        clearInput()
        runner.start()
    }

    private func finish() {
        lastScore = drill.found
        record = model.training.submit(drill.found, for: .chords)
    }
}
