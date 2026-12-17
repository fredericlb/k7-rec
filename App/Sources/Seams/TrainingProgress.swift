// What the training section keeps: the note drill's per-note statistics and each exercise's best score, in UserDefaults.
import Foundation
import Observation
import RehearsalTraining

enum Exercise: String, CaseIterable, Identifiable {
    case notes, chords, ear, randomChords
    var id: String { rawValue }
}

@Observable @MainActor
final class TrainingProgress {
    @ObservationIgnored private let defaults: UserDefaults
    private(set) var noteStats: NoteStats
    private(set) var bests: [String: Int]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        noteStats = defaults.data(forKey: "trainingNoteStats").flatMap { try? JSONDecoder().decode(NoteStats.self, from: $0) } ?? NoteStats()
        bests = defaults.dictionary(forKey: "trainingBests") as? [String: Int] ?? [:]
    }

    func best(_ exercise: Exercise) -> Int { bests[exercise.rawValue] ?? 0 }

    /// Keeps a score when it beats the best; true when it did.
    @discardableResult func submit(_ score: Int, for exercise: Exercise) -> Bool {
        guard score > best(exercise) else { return false }
        bests[exercise.rawValue] = score
        defaults.set(bests, forKey: "trainingBests")
        return true
    }

    func record(_ ref: NoteRef, correct: Bool) {
        noteStats.record(ref, correct: correct)
        defaults.set(try? JSONEncoder().encode(noteStats), forKey: "trainingNoteStats")
    }
}
