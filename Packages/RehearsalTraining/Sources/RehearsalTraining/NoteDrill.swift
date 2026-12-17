// The note drill's deal: five natural notes on a treble or bass staff, the focus and review notes coming back.
import Foundation

public struct NoteItem: DrillItem {
    public let clef: Clef
    public let note: Note
    public init(clef: Clef, note: Note) { (self.clef, self.note) = (clef, note) }
    public var ref: NoteRef { NoteRef(clef: clef, step: note.step) }
    public var answerLabel: String { note.letter.name }
}

public struct NoteDealer: DrillDealer {
    public init() {}

    public func deal(rules: DrillLevel, review: [NoteRef], focus: [NoteRef], rng: Rng) -> (group: DrillGroup<NoteItem>, review: [NoteRef]) {
        let draft = randomGroup(ledgerNotes: rules.ledgerNotes, focus: focus, rng: rng)
        var notes = draft.notes
        var used = Set<Int>()
        var taken: [NoteRef] = []
        for entry in review where taken.count < Drilling.reviewPerGroup && entry.clef == draft.clef {
            let note = entry.note
            let ledger = note.isOutOfStaff(in: draft.clef)
            let slots = notes.indices.filter { !used.contains($0) && notes[$0].isOutOfStaff(in: draft.clef) == ledger }
            // A slot where the queued note does not repeat next door, else any slot of its side.
            let clean = slots.first { i in (i == 0 || notes[i - 1].step != note.step) && (i == notes.count - 1 || notes[i + 1].step != note.step) }
            guard let slot = clean ?? slots.first else { continue }
            notes[slot] = note
            used.insert(slot)
            taken.append(entry)
        }
        let rest = review.filter { entry in !taken.contains(entry) }
        return (DrillGroup(clef: draft.clef, items: notes.map { NoteItem(clef: draft.clef, note: $0) }), rest)
    }
}
