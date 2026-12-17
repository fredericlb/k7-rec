// Note on and note off from every MIDI source, USB, Bluetooth or network, through CoreMIDI's universal packets.
import CoreMIDI
import Observation

@Observable @MainActor
final class CoreMIDIKeys: MIDIKeys {
    private(set) var deviceCount = 0
    @ObservationIgnored private var owner: AnyObject?
    @ObservationIgnored private var handler: ((Int, Bool) -> Void)?
    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var port = MIDIPortRef()
    @ObservationIgnored private var connected: [MIDIEndpointRef] = []
    @ObservationIgnored private var running = false

    func listen(owner: AnyObject, _ handler: @escaping (Int, Bool) -> Void) {
        (self.owner, self.handler) = (owner, handler)
        start()
    }

    func release(owner: AnyObject) {
        if self.owner === owner { (self.owner, handler) = (nil, nil) }
    }

    /// CoreMIDI starts with the first screen that listens and stays up while the app lives.
    private func start() {
        guard !running else { return }
        let forward: @Sendable (Int, Bool) -> Void = { [weak self] key, down in Task { @MainActor in self?.handler?(key, down) } }
        let changed: @Sendable () -> Void = { [weak self] in Task { @MainActor in self?.connectAll() } }
        guard MIDIClientCreateWithBlock("K7 REC" as CFString, &client, Self.notify(changed)) == noErr,
              MIDIInputPortCreateWithProtocol(client, "K7 REC keys" as CFString, ._1_0, &port, Self.receive(forward)) == noErr
        else { return }
        running = true
        connectAll()
    }

    /// Listens to every source present now, one connection each, again after a device comes or goes.
    private func connectAll() {
        guard running else { return }
        for source in connected { MIDIPortDisconnectSource(port, source) }
        connected = (0..<MIDIGetNumberOfSources()).map { MIDIGetSource($0) }
        for source in connected { MIDIPortConnectSource(port, source, nil) }
        deviceCount = connected.count
    }

    // These are built outside the main actor: CoreMIDI calls them on its own thread.
    nonisolated private static func notify(_ changed: @escaping @Sendable () -> Void) -> MIDINotifyBlock {
        { notification in if notification.pointee.messageID == .msgSetupChanged { changed() } }
    }

    nonisolated private static func receive(_ forward: @escaping @Sendable (Int, Bool) -> Void) -> MIDIReceiveBlock {
        { list, _ in
            let first = UnsafeRawPointer(list) + MemoryLayout<MIDIEventList>.offset(of: \.packet)!
            var packet = first.assumingMemoryBound(to: MIDIEventPacket.self)
            for _ in 0..<list.pointee.numPackets {
                let words = UnsafeRawPointer(packet).advanced(by: MemoryLayout<MIDIEventPacket>.offset(of: \.words)!)
                for i in 0..<Int(packet.pointee.wordCount) {
                    let word = words.load(fromByteOffset: i * 4, as: UInt32.self)
                    // A MIDI 1.0 channel voice message: type 2, then status, key, velocity.
                    guard word >> 28 == 2 else { continue }
                    let status = (word >> 16) & 0xF0, key = Int((word >> 8) & 0x7F), velocity = word & 0x7F
                    if status == 0x90 { forward(key, velocity > 0) } else if status == 0x80 { forward(key, false) }
                }
                packet = UnsafePointer(MIDIEventPacketNext(packet))
            }
        }
    }
}
