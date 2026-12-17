// The pieces the four exercises share: the score line, the clock, the lives, the start card and the answer keys.
import RehearsalTraining
import SwiftUI

/// Runs a drill's clock: ticks it about every 50 ms, and stops when the run is over or the screen goes.
@Observable @MainActor
final class DrillRunner<Dealer: DrillDealer> {
    private(set) var drill: Drill<Dealer>
    @ObservationIgnored private var task: Task<Void, Never>?

    init(dealer: Dealer) { drill = Drill(dealer: dealer) }

    func start(focus: [Dealer.Item.Ref] = []) {
        drill.focus = focus
        drill.start()
        task?.cancel()
        task = Task { [weak self] in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                let now = ContinuousClock.now
                self?.drill.tick((now - last) / .seconds(1))
                last = now
                if self?.drill.phase == .over { break }
            }
        }
    }

    func answer(correct: Bool, typed: String? = nil) { drill.answer(correct: correct, typed: typed) }
    func stop() { task?.cancel() }
}

/// Level, what was found and the five lives, above the clock.
struct ScoreLine: View {
    let level: Int
    let found: Int
    let lost: Int
    var foundLabel = "found"

    var body: some View {
        HStack(spacing: K7Space.s12) {
            Text("Level \(level)").font(.headline)
            Text("\(found) \(foundLabel)").font(.subheadline).foregroundStyle(k7.textSecondary).monospacedDigit()
            Spacer()
            Lives(lost: lost)
        }
        .accessibilityElement(children: .combine)
    }
}

struct Lives: View {
    let lost: Int
    var total = Drilling.maxMistakes

    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<total, id: \.self) { i in
                Circle().fill(i < lost ? k7.fillControl : k7.record).frame(width: 10, height: 10)
            }
        }
        .accessibilityLabel("\(total - lost) of \(total) lives left")
    }
}

/// The time left as a capsule that empties and turns to the record colour when low.
struct ClockBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(k7.fillControl)
                Capsule().fill(fraction < 0.3 ? k7.record : k7.accent).frame(width: max(0, geo.size.width * fraction))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}

/// What an exercise shows before a run and after it: what it is, the best score, and the button.
struct StartCard: View {
    let title: String
    let text: String
    let best: Int
    var score: Int?
    var record = false
    let start: () -> Void

    var body: some View {
        VStack(spacing: K7Space.s16) {
            if let score {
                Text(record ? "New best" : "Run over").font(.subheadline.weight(.semibold)).foregroundStyle(record ? k7.accentSoft : k7.textSecondary)
                Text("\(score)").font(.system(size: 64, weight: .light)).monospacedDigit()
            } else {
                Text(title).font(.title2.weight(.semibold))
                Text(text).font(.callout).foregroundStyle(k7.textSecondary).multilineTextAlignment(.center)
            }
            if best > 0 { Text("Best \(best)").font(.subheadline).foregroundStyle(k7.textTertiary).monospacedDigit() }
            Button(action: start) {
                Label(score == nil ? "Start" : "Play again", systemImage: "play.fill").font(.headline).frame(minWidth: 180, minHeight: K7Size.touch)
            }
            .buttonStyle(.glassProminent)
            .tint(k7.accent)
        }
        .padding(K7Space.s24)
        .frame(maxWidth: .infinity)
        .card()
    }
}

/// An answer key: a quiet fill, a 52 pt touch target, the accent when picked.
struct AnswerKey: View {
    let label: String
    var second: String?
    var on = false
    var wide = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 1) {
                Text(label).font(.system(size: 20, weight: .semibold))
                if let second { Text(second).font(.system(size: 11, weight: .medium)).foregroundStyle(on ? k7.onAccent.opacity(0.8) : k7.textTertiary) }
            }
            .foregroundStyle(on ? k7.onAccent : k7.text)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(on ? k7.accent : k7.fillControl, in: RoundedRectangle(cornerRadius: K7Radius.key))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(second.map { "\(label), \($0)" } ?? label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One line that says what just happened, in the colour of how it went.
struct Verdict: View {
    let text: String
    var good = false

    var body: some View {
        Text(text).font(.callout.weight(.semibold)).foregroundStyle(good ? k7.accentSoft : k7.record)
            .frame(maxWidth: .infinity, minHeight: 24).multilineTextAlignment(.center)
    }
}

extension AppModel {
    /// A header subtitle that says a MIDI keyboard is connected, when one is.
    func headline(_ text: String) -> String { midi.deviceCount > 0 ? "\(text) · MIDI keyboard" : text }
}
