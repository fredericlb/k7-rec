import CoreMIDI
import XCTest
@testable import K7Rec

@MainActor
final class CoreMIDIKeysTests: XCTestCase {
    /// A source of our own sends a note on and a note off; the real listener hears both, with their keys.
    func testAKeyFromAVirtualSourceReachesTheListener() async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("The iOS simulator does not carry the host's MIDI events; this runs on the Mac.")
        #else
        let keys = CoreMIDIKeys()
        let owner = MIDIListener()
        var heard: [String] = []
        keys.listen(owner: owner) { key, down in heard.append("\(key)\(down ? "+" : "-")") }

        var client = MIDIClientRef(), source = MIDIEndpointRef()
        MIDIClientCreate("K7 REC test" as CFString, nil, nil, &client)
        MIDISourceCreate(client, "K7 REC test keys" as CFString, &source)
        addTeardownBlock { MIDIEndpointDispose(source); MIDIClientDispose(client) }
        // The listener reconnects when the setup changes: wait until it counts the new source.
        for _ in 0..<40 where keys.deviceCount == 0 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertGreaterThan(keys.deviceCount, 0)

        func send(_ status: UInt8, _ key: UInt8, _ velocity: UInt8) {
            var list = MIDIPacketList()
            let packet = MIDIPacketListInit(&list)
            _ = MIDIPacketListAdd(&list, 256, packet, 0, 3, [status, key, velocity])
            MIDIReceived(source, &list)
        }
        send(0x90, 60, 90)
        send(0x90, 64, 0)
        send(0x80, 60, 0)
        try await Task.sleep(for: .milliseconds(300))
        // A note on with velocity 0 is a note off.
        XCTAssertEqual(heard, ["60+", "64-", "60-"])

        keys.release(owner: owner)
        send(0x90, 67, 90)
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(heard.count, 3)
        #endif
    }
}
