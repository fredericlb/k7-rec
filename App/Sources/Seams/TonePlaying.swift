// What the training screens sound notes through: the real one is a piano sampler, the fake only remembers what it was asked
// (docs/training.md).
import Foundation

@MainActor
protocol TonePlaying: AnyObject {
    /// Sounds MIDI keys together after `delay` seconds, each ringing `length` seconds.
    func play(_ keys: [Int], after delay: TimeInterval, length: TimeInterval)
    /// Silences what rings and gives the audio session back.
    func rest()
}

@MainActor
final class FakeTonePlayer: TonePlaying {
    private(set) var played: [(keys: [Int], delay: TimeInterval)] = []
    private(set) var rested = 0

    func play(_ keys: [Int], after delay: TimeInterval, length: TimeInterval) { played.append((keys, delay)) }
    func rest() { rested += 1 }
}
