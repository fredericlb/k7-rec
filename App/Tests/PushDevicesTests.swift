import RehearsalPush
import XCTest
@testable import K7Rec

@MainActor
final class PushDevicesTests: XCTestCase {
    private func device(_ name: String, _ byte: UInt8) -> PairedDevice {
        PairedDevice(host: "h", port: 1, fingerprint: Data([byte]), token: "t", name: name)
    }

    func testTheReceiverAnEarlierVersionKeptStaysAndAnotherJoinsIt() throws {
        let secrets = MemorySecrets()
        secrets.set(String(decoding: try JSONEncoder().encode(device("Phone", 1)), as: UTF8.self), for: "androidPush.device")
        let push = AndroidPush(secrets: secrets)
        XCTAssertEqual(push.paired.map(\.name), ["Phone"])
        push.keep(device("TV", 2))
        push.keep(device("TV again", 2))
        XCTAssertEqual(AndroidPush(secrets: secrets).paired.map(\.name), ["Phone", "TV again"])
        push.forget(push.paired[0])
        XCTAssertEqual(AndroidPush(secrets: secrets).paired.map(\.name), ["TV again"])
    }
}
