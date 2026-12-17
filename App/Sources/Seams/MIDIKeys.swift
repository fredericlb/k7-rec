// The MIDI keyboards the training screens listen to: the real one is CoreMIDI, the fake is driven by a test (docs/training.md).
import Foundation
import Observation

@MainActor
protocol MIDIKeys: AnyObject {
    /// How many MIDI sources are connected right now.
    var deviceCount: Int { get }
    /// Listens to the keys (0...127, and whether the key went down) for `owner`, starting CoreMIDI the first time; the
    /// latest owner is the one heard.
    func listen(owner: AnyObject, _ handler: @escaping (Int, Bool) -> Void)
    /// Stops the owner's listening, unless another screen has taken over since: a screen going away after the next one
    /// appeared must not silence it.
    func release(owner: AnyObject)
}

/// What a screen holds to listen with.
final class MIDIListener {}

@Observable @MainActor
final class FakeMIDIKeys: MIDIKeys {
    var deviceCount = 0
    @ObservationIgnored private var owner: AnyObject?
    @ObservationIgnored private var handler: ((Int, Bool) -> Void)?

    func listen(owner: AnyObject, _ handler: @escaping (Int, Bool) -> Void) { (self.owner, self.handler) = (owner, handler) }
    func release(owner: AnyObject) { if self.owner === owner { (self.owner, handler) = (nil, nil) } }
    var listening: Bool { owner != nil }
    func send(_ key: Int, down: Bool = true) { handler?(key, down) }
}
