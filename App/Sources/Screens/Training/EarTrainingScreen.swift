// Ear training: a note is played and written, a second one is played and hidden, and the player says how many
// semitones apart they are. Choices in docs/training.md.
import RehearsalTraining
import SwiftUI

/// One run of the ear game: the rounds, their timing and the score.
@Observable @MainActor
final class EarSession {
    enum Phase { case idle, listening, asking, result, over }
    private(set) var phase = Phase.idle
    private(set) var round: EarRound?
    private(set) var picked: Int?
    private(set) var progress = EarProgress()
    private(set) var right = 0
    private(set) var wrong = 0
    private(set) var leveledUp = false
    @ObservationIgnored private let tones: TonePlaying
    @ObservationIgnored private var task: Task<Void, Never>?
    /// The second note starts this long after the first; both ring for `noteLength`.
    static let gap = 0.9, noteLength = 0.7, rightPause = 1.1, wrongPause = 1.9

    init(tones: TonePlaying) { self.tones = tones }

    func restart() {
        (right, wrong, progress, leveledUp) = (0, 0, EarProgress(), false)
        startRound(avoid: nil)
    }

    func startRound(avoid: Int?) {
        task?.cancel()
        let next = EarRound.build(level: progress.level, avoid: avoid)
        (round, picked, phase, leveledUp) = (next, nil, .listening, false)
        sound(next)
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.gap))
            guard !Task.isCancelled, self?.round == next else { return }
            self?.phase = .asking
        }
    }

    func replay() { if phase == .asking, let round { sound(round) } }

    func answer(_ value: Int) {
        guard phase == .asking, let round, round.options.contains(value) else { return }
        let correct = value == round.semitones
        let before = progress.level
        progress = progress.advanced(correct: correct)
        leveledUp = progress.level > before
        picked = value
        phase = .result
        if correct { right += 1 } else { wrong += 1 }
        // The hidden note rings again, now that it is named.
        tones.play([round.target], after: 0.15, length: Self.noteLength)
        let over = !correct && wrong >= Drilling.maxMistakes
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(correct ? Self.rightPause : Self.wrongPause))
            guard !Task.isCancelled, let self else { return }
            if over { phase = .over } else { startRound(avoid: round.semitones) }
        }
    }

    func stop() { task?.cancel(); tones.rest() }

    private func sound(_ round: EarRound) {
        tones.play([round.root], after: 0, length: Self.noteLength)
        tones.play([round.target], after: Self.gap, length: Self.noteLength)
    }
}

struct EarTrainingScreen: View {
    @Environment(AppModel.self) private var model
    @State private var session: EarSession?
    @State private var record = false
    @State private var finished = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    var body: some View {
        ScrollView {
            VStack(spacing: K7Space.s16) {
                if let session, session.phase != .idle, session.phase != .over, let round = session.round {
                    ScoreLine(level: session.progress.level, found: session.right, lost: session.wrong, foundLabel: "right")
                    staff(session, round)
                    verdict(session, round)
                    options(session, round)
                } else {
                    StartCard(title: "Ear training", text: "Hear two notes, the second one hidden. How many semitones apart are they?",
                              best: model.training.best(.ear), score: finished ? session?.right : nil, record: record) { begin() }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, metrics.margin).padding(.top, 8).padding(.bottom, K7Space.s64)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .k7Header("Ear training", subtitle: "Name the interval")
        .onChange(of: session?.phase) { _, phase in if phase == .over { finish() } }
        .sensoryFeedback(.success, trigger: session?.right)
        .sensoryFeedback(.error, trigger: session?.wrong)
        .onAppear { if session == nil { session = EarSession(tones: model.tones) } }
        .onDisappear { session?.stop() }
    }

    private func staff(_ session: EarSession, _ round: EarRound) -> some View {
        let first = Ear.staffPitch(round.root)
        let second = Ear.staffPitch(round.target)
        // Both notes share the first one's clef, so the hidden note reads against the same lines.
        let clef = first.clef
        let hidden = session.phase == .listening || session.phase == .asking
        let columns = [
            StaffColumn(id: 0, marks: [StaffMark(id: 0, offset: first.pitch.offset(in: clef), accidental: first.pitch.accidental, tone: .plain)]),
            StaffColumn(id: 1, marks: [hidden ? StaffMark(id: 1, offset: 4, tone: .ghost)
                : StaffMark(id: 1, offset: second.pitch.offset(in: clef), accidental: second.pitch.accidental,
                            tone: session.picked == round.semitones ? .right : .wrong)]),
        ]
        return StaffView(clef: clef, columns: columns, space: metrics.wide ? 15 : 11).padding(.vertical, 4).card()
    }

    @ViewBuilder private func verdict(_ session: EarSession, _ round: EarRound) -> some View {
        switch session.phase {
        case .listening: Verdict(text: "Listen…", good: true)
        case .asking:
            Button { session.replay() } label: { Label("Hear it again", systemImage: "speaker.wave.2.fill").font(.callout.weight(.semibold)) }
                .buttonStyle(.plain).foregroundStyle(k7.accentIcon).frame(minHeight: K7Size.touch)
        case .result:
            let right = session.picked == round.semitones
            Verdict(text: right ? "\(Ear.noteName(round.target)): \(Ear.intervalName(round.semitones))" + (session.leveledUp ? " · Level \(session.progress.level)" : "")
                    : "It was \(round.semitones), \(Ear.intervalName(round.semitones)) (\(Ear.noteName(round.target)))", good: right)
        default: EmptyView()
        }
    }

    private func options(_ session: EarSession, _ round: EarRound) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: K7Space.s8), count: min(4, max(2, round.options.count)))
        return LazyVGrid(columns: columns, spacing: K7Space.s8) {
            ForEach(round.options, id: \.self) { value in
                AnswerKey(label: "\(value)", second: Ear.intervalName(value), on: session.phase == .result && value == round.semitones) { session.answer(value) }
                    .opacity(session.phase == .result && value != round.semitones && value != session.picked ? 0.4 : 1)
            }
        }
    }

    private func begin() {
        finished = false
        record = false
        session?.restart()
    }

    private func finish() {
        guard let session else { return }
        finished = true
        record = model.training.submit(session.right, for: .ear)
    }
}
