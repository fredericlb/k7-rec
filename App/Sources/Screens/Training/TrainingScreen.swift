// The Training tab: a list of exercises, each opening its own page. Choices in docs/training.md.
import SwiftUI

extension Exercise {
    var title: String {
        switch self {
        case .notes: "Note drill"
        case .chords: "Chord drill"
        case .ear: "Ear training"
        case .randomChords: "Random chords"
        }
    }

    var text: String {
        switch self {
        case .notes: "Read five notes at a time on a treble or bass staff."
        case .chords: "Name three chords: root, accidental, quality."
        case .ear: "Hear two notes, the second hidden. How many semitones apart?"
        case .randomChords: "A chord is called out. Tap it before the clock runs out."
        }
    }

    var symbol: String {
        switch self {
        case .notes: "music.note.list"
        case .chords: "music.quarternote.3"
        case .ear: "ear"
        case .randomChords: "pianokeys"
        }
    }
}

struct TrainingScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.horizontalSizeClass) private var sizeClass
    private var metrics: Metrics { Metrics(sizeClass) }

    var body: some View {
        NavigationStack {
            ScrollView {
                CardRows(items: Exercise.allCases, separatorInset: 74) { exercise in
                    NavigationLink(value: exercise) {
                        RowLabel(title: exercise.title, second: exercise.text, value: model.training.best(exercise) > 0 ? "\(model.training.best(exercise))" : nil) {
                            IconTile(symbol: exercise.symbol)
                        }
                        .padding(.leading, K7Space.s20).padding(.trailing, K7Space.s16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(model.training.best(exercise) > 0 ? "Best score \(model.training.best(exercise))" : "")
                }
                .padding(.horizontal, metrics.margin).padding(.top, 8)
            }
            .screenBackground()
            .k7Header("Training", subtitle: count(Exercise.allCases.count, "exercise"))
            .navigationDestination(for: Exercise.self) { exercise in
                switch exercise {
                case .notes: NoteDrillScreen()
                case .chords: ChordDrillScreen()
                case .ear: EarTrainingScreen()
                case .randomChords: RandomChordsScreen()
                }
            }
        }
    }
}
