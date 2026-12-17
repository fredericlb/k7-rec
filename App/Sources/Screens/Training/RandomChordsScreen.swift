// Random chords: a chord is called out and the player taps it on the piano before the clock runs out. Any octave and
// any inversion count; only the notes have to match. Choices in docs/training.md.
import RehearsalTraining
import SwiftUI

@Observable @MainActor
final class RandomChordsSession {
    enum Phase { case idle, asking, solved, missed }
    private(set) var phase = Phase.idle
    private(set) var prompt = RandomChords.random()
    /// The pitch classes tapped on the screen, and the keys down on a MIDI keyboard.
    private(set) var tapped = Set<Int>()
    private var midiKeys = Set<Int>()
    var held: Set<Int> { tapped.union(midiKeys.map { $0 % 12 }) }
    private(set) var count = 0
    private(set) var streak = 0
    private(set) var bestStreak = 0
    private(set) var misses = 0
    /// The share of the chord's time left, 1 down to 0.
    private(set) var left = 1.0
    @ObservationIgnored private let tones: TonePlaying
    @ObservationIgnored private var task: Task<Void, Never>?
    static let advance = 0.8, missPause = 1.4

    init(tones: TonePlaying) { self.tones = tones }

    var level: Int { RandomChords.level(correct: count) }

    func start() {
        (count, streak, misses, tapped, midiKeys) = (0, 0, 0, [], [])
        next()
    }

    func toggle(_ pc: Int) {
        guard phase == .asking else { return }
        if tapped.contains(pc) { tapped.remove(pc) } else {
            tapped.insert(pc)
            tones.play([60 + pc], after: 0, length: 0.6)
        }
        solveIfPlayed()
    }

    /// A key down or up on a MIDI keyboard; the chord is judged on key down, like a tap.
    func midi(_ key: Int, down: Bool) {
        guard phase == .asking else { return }
        if down { midiKeys.insert(key); tones.play([key], after: 0, length: 0.6) } else { midiKeys.remove(key) }
        if down { solveIfPlayed() }
    }

    private func solveIfPlayed() {
        guard prompt.matches(held: held) else { return }
        phase = .solved
        count += 1
        streak += 1
        bestStreak = max(bestStreak, streak)
        task?.cancel()
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Self.advance))
            if !Task.isCancelled { self?.next() }
        }
    }

    func skip() {
        guard phase == .asking else { return }
        streak = 0
        next()
    }

    func next() {
        task?.cancel()
        prompt = RandomChords.random(level: level, avoid: prompt.symbol)
        (tapped, midiKeys, left, phase) = ([], [], 1, .asking)
        let limit = RandomChords.timeLimit(level: level)
        let shown = prompt
        task = Task { [weak self] in
            let begin = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                guard let self, self.phase == .asking, self.prompt == shown else { return }
                let used = (ContinuousClock.now - begin) / .seconds(1)
                left = max(0, 1 - used / limit)
                if left > 0 { continue }
                phase = .missed
                streak = 0
                misses += 1
                try? await Task.sleep(for: .seconds(Self.missPause))
                if !Task.isCancelled { next() }
                return
            }
        }
    }

    func stop() { task?.cancel(); phase = .idle; tones.rest() }
}

struct RandomChordsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var listener = MIDIListener()
    @State private var session: RandomChordsSession?
    @State private var hint = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    var body: some View {
        ScrollView {
            VStack(spacing: K7Space.s16) {
                if let session, session.phase != .idle {
                    run(session)
                } else {
                    StartCard(title: "Random chords", text: "A chord is called out. Tap its notes on the keyboard before the clock runs out; any octave, any inversion.",
                              best: model.training.best(.randomChords)) { begin() }
                }
            }
            .frame(maxWidth: 640)
            .padding(.horizontal, metrics.margin).padding(.top, 8).padding(.bottom, K7Space.s64)
            .frame(maxWidth: .infinity)
        }
        .screenBackground()
        .k7Header("Random chords", subtitle: model.headline("Play what is called"))
        .onAppear {
            if session == nil { session = RandomChordsSession(tones: model.tones) }
            model.midi.listen(owner: listener) { key, down in session?.midi(key, down: down) }
        }
        .onDisappear { finish(); session?.stop(); model.midi.release(owner: listener) }
        .sensoryFeedback(.success, trigger: session?.count)
        .sensoryFeedback(.error, trigger: session?.misses)
    }

    private func run(_ session: RandomChordsSession) -> some View {
        let limit = RandomChords.timeLimit(level: session.level)
        let notes = RandomChords.maxNotes(level: session.level)
        return VStack(spacing: K7Space.s16) {
            HStack {
                Text("Level \(session.level)").font(.headline)
                Text(String(format: "%.2f s", limit) + (notes > 3 ? " · \(notes) notes" : "")).font(.subheadline).foregroundStyle(k7.textSecondary).monospacedDigit()
                Spacer()
                Text("Streak \(session.streak)").font(.subheadline).foregroundStyle(k7.textSecondary).monospacedDigit()
            }
            ClockBar(fraction: session.left)
            VStack(spacing: 4) {
                Text(session.prompt.symbol).font(.system(size: 72, weight: .light)).minimumScaleFactor(0.6).lineLimit(1)
                    .foregroundStyle(session.phase == .solved ? k7.accentSoft : session.phase == .missed ? k7.record : k7.text)
                Text(session.prompt.quality).font(.callout).foregroundStyle(k7.textSecondary)
                Text(status(session)).font(.callout.weight(.semibold)).foregroundStyle(session.phase == .missed ? k7.record : k7.accentSoft)
                    .frame(minHeight: 24)
            }
            .frame(maxWidth: .infinity).padding(.vertical, K7Space.s16).card()
            PianoOctave(selected: session.held, height: metrics.wide ? 220 : 170) { session.toggle($0) }
            HStack {
                Button { hint.toggle() } label: { Label(hint ? session.prompt.names.joined(separator: " ") : "Hint", systemImage: "lightbulb").frame(minHeight: K7Size.touch) }
                Spacer()
                Button { session.skip() } label: { Label("Skip", systemImage: "forward.end").frame(minHeight: K7Size.touch) }
                Spacer()
                Button { finish(); session.stop() } label: { Label("Stop", systemImage: "stop.fill").frame(minHeight: K7Size.touch) }
            }
            .buttonStyle(.plain).foregroundStyle(k7.accentIcon)
            .onChange(of: session.prompt) { hint = false }
            .disabled(session.phase == .idle)
        }
    }

    private func status(_ session: RandomChordsSession) -> String {
        switch session.phase {
        case .solved: "Correct"
        case .missed: "Time's up"
        default: session.held.isEmpty ? (model.midi.deviceCount > 0 ? "Play the chord" : "Tap the notes of the chord") : RandomChords.heldNames(Set(session.held.map { 60 + $0 }))
        }
    }

    private func begin() { session?.start() }

    private func finish() {
        guard let session else { return }
        model.training.submit(session.count, for: .randomChords)
    }
}
