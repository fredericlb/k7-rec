// The rules of the two reading drills as one state machine: rounds of items on a clock that tightens with the level,
// a correction step after a miss, missed items coming back, five misses ending the run. Choices in docs/training.md.
import Foundation

public enum DrillPhase: Sendable { case idle, playing, correction, reveal, over }

public struct DrillLevel: Equatable, Sendable {
    public let level: Int
    /// Time for one group.
    public let groupTime: TimeInterval
    /// How many notes of a group sit outside the staff.
    public let ledgerNotes: Int
}

public enum Drilling {
    public static let groupsPerLevel = 5
    public static let maxMistakes = 5
    public static let minGroupTime: TimeInterval = 2
    public static let maxCorrectionTries = 3
    public static let reviewQueueLimit = 12
    public static let reviewPerGroup = 2
    /// How long a round's result stays on screen.
    public static let revealWrong: TimeInterval = 1.4, revealTimeout: TimeInterval = 1.4
    public static let revealClear: TimeInterval = 0.55, revealCorrected: TimeInterval = 0.9

    private static let table: [(TimeInterval, Int)] = [(8, 0), (7, 0), (7, 1), (7, 1), (6.5, 1), (6.5, 2), (6.4, 2), (6.3, 3)]

    /// The clock and the ledger quota are fixed up to level 7; each level after is 0.1 s faster.
    public static func rules(level: Int) -> DrillLevel {
        let safe = max(0, level)
        let base = table[min(safe, table.count - 1)]
        let extra = Double(max(0, safe - (table.count - 1)))
        return DrillLevel(level: safe, groupTime: max(minGroupTime, base.0 - extra * 0.1), ledgerNotes: base.1)
    }
}

public enum DrillFeedback: Equatable, Sendable {
    case none, clear
    case corrected(expected: String)
    case wrong(at: Int, expected: String, typed: String?)
    case timeout(at: Int, expected: String)
}

/// What a drill deals: a thing to read, what it is remembered by, and the answer it expects.
public protocol DrillItem: Equatable, Sendable {
    associatedtype Ref: Hashable & Sendable
    var ref: Ref { get }
    /// The right answer as the player writes it, shown when it is missed.
    var answerLabel: String { get }
}

public struct DrillGroup<Item: DrillItem>: Equatable, Sendable {
    public let clef: Clef
    public let items: [Item]
    public init(clef: Clef, items: [Item]) { (self.clef, self.items) = (clef, items) }
}

public protocol DrillDealer: Sendable {
    associatedtype Item: DrillItem
    /// A fresh group for the level; up to two remembered misses come back in it, and `review` is returned without them.
    func deal(rules: DrillLevel, review: [Item.Ref], focus: [Item.Ref], rng: Rng) -> (group: DrillGroup<Item>, review: [Item.Ref])
}

public struct Drill<Dealer: DrillDealer>: Sendable {
    public typealias Item = Dealer.Item
    public private(set) var phase = DrillPhase.idle
    public private(set) var group: DrillGroup<Item>?
    /// The next item to answer; the group's size once solved.
    public private(set) var index = 0
    public private(set) var found = 0
    public private(set) var mistakes = 0
    public private(set) var groupNumber = 0
    /// Play time since the run began, to time the level-up announcement.
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var level = 0
    public private(set) var clearsInLevel = 0
    public private(set) var levelChangedAt: TimeInterval = 0
    public private(set) var timeLimit: TimeInterval
    public private(set) var timeLeft: TimeInterval
    public private(set) var revealLeft: TimeInterval = 0
    public private(set) var feedback = DrillFeedback.none
    public private(set) var clefChanged = false
    public private(set) var reviewQueue: [Item.Ref] = []
    public private(set) var correctionTries = 0
    /// The things the player is weakest at, dealt more often.
    public var focus: [Item.Ref] = []
    private let dealer: Dealer

    public init(dealer: Dealer) {
        self.dealer = dealer
        timeLimit = Drilling.rules(level: 0).groupTime
        timeLeft = timeLimit
    }

    public var current: Item? { group.flatMap { index < $0.items.count ? $0.items[index] : nil } }
    public var isAnswering: Bool { (phase == .playing || phase == .correction) && current != nil }
    /// True for a moment after the level went up, to announce it.
    public func announcesLevel(window: TimeInterval = 2.6) -> Bool { phase == .playing && level > 0 && elapsed - levelChangedAt < window }
    /// The group's remaining time as a share of its own budget.
    public var timeFraction: Double {
        phase == .idle || phase == .over ? 0 : max(0, min(1, timeLeft / max(0.001, timeLimit)))
    }

    /// A fresh run, whatever the phase: the focus stays, everything else starts over.
    public mutating func start(rng: Rng = systemRng) {
        let keep = focus
        self = Drill(dealer: dealer)
        focus = keep
        beginGroup(number: 1, rng: rng)
    }

    /// Judges one answer; `typed` is what the player gave, shown when it is wrong.
    public mutating func answer(correct: Bool, typed: String? = nil) {
        guard isAnswering, let group, let item = current else { return }
        if correct {
            if phase == .correction {
                reveal(.corrected(expected: item.answerLabel), Drilling.revealCorrected)
                correctionTries = 0
                return
            }
            index += 1
            found += 1
            if index >= group.items.count {
                completeGroup()
                reveal(.clear, Drilling.revealClear)
            }
            return
        }
        if phase == .correction {
            correctionTries += 1
            if correctionTries >= Drilling.maxCorrectionTries {
                correctionTries = 0
                reveal(.wrong(at: index, expected: item.answerLabel, typed: typed), Drilling.revealWrong)
            }
            return
        }
        miss(item, group: group, feedback: .wrong(at: index, expected: item.answerLabel, typed: typed), reveal: Drilling.revealWrong)
    }

    /// Moves the clocks on by `dt`: the group's, the result's, and the run's.
    public mutating func tick(_ dt: TimeInterval, rng: Rng = systemRng) {
        guard dt > 0, phase == .playing || phase == .reveal || phase == .correction else { return }
        elapsed += dt
        switch phase {
        case .correction: return
        case .playing:
            guard let group, let item = current else { return }
            timeLeft -= dt
            if timeLeft > 0 { return }
            timeLeft = 0
            miss(item, group: group, feedback: .timeout(at: index, expected: item.answerLabel), reveal: Drilling.revealTimeout)
        default:
            revealLeft -= dt
            if revealLeft > 0 { return }
            if mistakes >= Drilling.maxMistakes { phase = .over; revealLeft = 0 } else { beginGroup(number: groupNumber + 1, rng: rng) }
        }
    }

    private mutating func reveal(_ feedback: DrillFeedback, _ seconds: TimeInterval) {
        phase = .reveal
        self.feedback = feedback
        revealLeft = seconds
    }

    private mutating func miss(_ item: Item, group: DrillGroup<Item>, feedback: DrillFeedback, reveal seconds: TimeInterval) {
        mistakes += 1
        reviewQueue.removeAll { $0 == item.ref }
        reviewQueue.append(item.ref)
        reviewQueue = Array(reviewQueue.suffix(Drilling.reviewQueueLimit))
        correctionTries = 0
        // The last life skips the correction step; there is nothing left to learn for.
        if mistakes >= Drilling.maxMistakes {
            reveal(feedback, seconds)
        } else {
            phase = .correction
            self.feedback = feedback
            revealLeft = 0
        }
    }

    private mutating func completeGroup() {
        clearsInLevel += 1
        if clearsInLevel >= Drilling.groupsPerLevel {
            clearsInLevel = 0
            level += 1
            levelChangedAt = elapsed
        }
    }

    private mutating func beginGroup(number: Int, rng: Rng) {
        let rules = Drilling.rules(level: level)
        let dealt = dealer.deal(rules: rules, review: reviewQueue, focus: focus, rng: rng)
        clefChanged = group == nil || group?.clef != dealt.group.clef
        group = dealt.group
        reviewQueue = dealt.review
        groupNumber = number
        index = 0
        phase = .playing
        timeLimit = rules.groupTime
        timeLeft = rules.groupTime
        revealLeft = 0
        correctionTries = 0
        feedback = .none
    }
}
