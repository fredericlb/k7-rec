// The server of a K7 a phone drives: an NWListener over TLS, announced by Bonjour, answering RemoteService.
// What a reader gets wrong: it listens only while "Remote control" is on and the app is open, the first request of a
// connection is read before anything is answered, and a take belongs to the K7 whatever happens to the connection.
import Foundation
import Network
import Observation
import RehearsalRemote
import Security
import UIKit

@Observable @MainActor
final class RemoteServer {
    private(set) var enabled: Bool
    private(set) var port: Int?
    private(set) var failure: String?
    /// "Recording started from <name>", set by an order of the phone and shown while a take runs.
    private(set) var banner: String?
    /// Bumped each time the pairing state changes, so a card showing the code or the controllers reads them again.
    private(set) var changes = 0

    @ObservationIgnored private let model: AppModel
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let vault: ControllerVault
    @ObservationIgnored private var listener: NWListener?
    @ObservationIgnored private var pairing: RemotePairing?
    @ObservationIgnored private var service: RemoteService?
    @ObservationIgnored private var peers: [ObjectIdentifier: RemotePeer] = [:]
    /// True from the listener's first `ready` until it fails or is cancelled; a suspended app comes back with it false.
    @ObservationIgnored private var listening = false
    private static let maxPeers = 16
    private static let enabledKey = "remote.enabled"
    private static let portKey = "remote.port"

    init(model: AppModel, defaults: UserDefaults = .standard, vault: ControllerVault = KeychainControllerVault()) {
        (self.model, self.defaults, self.vault) = (model, defaults, vault)
        enabled = defaults.bool(forKey: Self.enabledKey)
        if enabled { start() }
    }

    var code: String? { pairing?.code }
    var controllers: [PairedController] { vault.controllers() }

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        defaults.set(on, forKey: Self.enabledKey)
        on ? start() : stop()
    }

    func newCode() { pairing?.newCode(); changes += 1 }
    func revoke(_ id: String) { pairing?.revoke(id: id); changes += 1 }
    func revokeAll() { pairing?.revokeAll(); changes += 1 }

    /// Shows who is recording while the take runs; the K7's own stop clears it with the take.
    private func note(_ command: RemoteCommand, by who: String) {
        switch command {
        case .start: banner = "Recording started from \(who)"
        case .stop: banner = nil
        case .pause, .resume: break
        }
    }

    /// The banner is only for a take that is running.
    var shownBanner: String? { model.recording ? banner : nil }

    // MARK: listening

    private func start() {
        do {
            let made = try RemoteIdentity.load()
            let pairing = RemotePairing(fingerprint: made.fingerprint, vault: vault)
            pairing.newCode()
            self.pairing = pairing
            let service = RemoteService(pairing: pairing, recorder: RemoteRecorderAdapter(model: model)) { [weak self] command, who in
                Task { @MainActor in self?.note(command, by: who) }
            }
            self.service = service
            try listen(identity: made, saved: defaults.integer(forKey: Self.portKey))
            UIApplication.shared.isIdleTimerDisabled = true
            failure = nil
        } catch {
            failure = "Remote control could not start: \(error.localizedDescription)"
            stop()
            enabled = false
            defaults.set(false, forKey: Self.enabledKey)
        }
    }

    private func listen(identity: RemoteIdentity.Made, saved: Int) throws {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, sec_identity_create(identity.identity)!)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        // The port is kept between launches, so a phone's saved address stays good; a taken one is replaced.
        let wanted = NWEndpoint.Port(rawValue: UInt16(clamping: saved)).flatMap { saved > 0 ? $0 : nil }
        let listener = try wanted.flatMap { try? NWListener(using: NWParameters(tls: tls), on: $0) } ?? NWListener(using: NWParameters(tls: tls))
        listener.service = NWListener.Service(
            name: UIDevice.current.name, type: "_k7remote._tcp",
            txtRecord: NWTXTRecord(["fp": identity.fingerprint.prefix(8).map { String(format: "%02x", $0) }.joined()]))
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            Task { @MainActor in
                guard let self, let listener else { return }
                switch state {
                case .ready:
                    self.listening = true
                    self.port = listener.port.map { Int($0.rawValue) }
                    if let p = self.port { self.defaults.set(p, forKey: Self.portKey) }
                case .failed(let error):
                    self.listening = false
                    self.failure = "Remote control stopped: \(error.localizedDescription)"
                case .cancelled:
                    self.listening = false
                default: break
                }
            }
        }
        let service = self.service!
        listener.newConnectionHandler = { [weak self] connection in
            let peer = RemotePeer(connection: connection, service: service)
            peer.onClose = { [weak self] in Task { @MainActor in self?.peers[ObjectIdentifier(peer)] = nil } }
            // A stranger on the network cannot hold every slot: past sixteen connections the newest is dropped.
            Task { @MainActor in
                guard let self, self.peers.count < Self.maxPeers else { peer.close(); return }
                self.peers[ObjectIdentifier(peer)] = peer
                peer.start()
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        self.listener = listener
    }

    /// Called when the app comes to the front: iOS may have closed the listener while it was away.
    func ensureRunning() {
        guard enabled, !listening else { return }
        stop()
        start()
    }

    private func stop() {
        listener?.cancel()
        listener = nil
        for peer in peers.values { peer.close() }
        peers = [:]
        pairing?.closeCode()
        pairing = nil
        service = nil
        port = nil
        banner = nil
        listening = false
        UIApplication.shared.isIdleTimerDisabled = false
    }
}

/// One connection: it reads requests one at a time, answers each, and becomes an event stream when asked to.
final class RemotePeer: @unchecked Sendable {
    private let connection: NWConnection
    private let service: RemoteService
    private let queue = DispatchQueue(label: "rocks.k7.rec.remote.peer")
    private var buffer = Data()
    private var busy = false
    private var streaming = false
    private var feed: Task<Void, Never>?
    private var idle: DispatchWorkItem?
    var onClose: (() -> Void)?

    init(connection: NWConnection, service: RemoteService) { (self.connection, self.service) = (connection, service) }

    func start() {
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.close()
            default: break
            }
        }
        connection.start(queue: queue)
        receive()
        touch()
    }

    /// A connection that says nothing for 30 seconds, with no order running and no stream open, is closed.
    private func touch() {
        idle?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.busy || self.streaming { self.touch() } else { self.close() }
        }
        idle = item
        queue.asyncAfter(deadline: .now() + 30, execute: item)
    }

    func close() {
        idle?.cancel()
        feed?.cancel()
        connection.cancel()
        onClose?()
        onClose = nil
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, finished, error in
            guard let self else { return }
            if let data, !data.isEmpty { self.buffer.append(data); self.touch(); self.process() }
            if finished || error != nil { self.close() } else if !self.streaming { self.receive() }
        }
    }

    /// Takes one request out of the buffer when a whole one is there; the next waits for this one's answer.
    private func process() {
        guard !busy, !streaming else { return }
        switch HTTPParser.parse(buffer) {
        case .needMore: return
        case .failure(let status):
            send(HTTPResponse.error(status, "bad_request", "That request could not be read.").serialized(keepAlive: false)) { self.close() }
        case .request(let request, let used):
            buffer.removeFirst(used)
            busy = true
            Task { [service] in
                let reply = await service.handle(request)
                self.queue.async {
                    switch reply {
                    case .response(let response):
                        self.send(response.serialized()) { self.queue.async { self.busy = false; self.process() } }
                    case .stream:
                        self.streaming = true
                        self.send(SSE.head) { self.pump() }
                    case .file(let file):
                        self.sendFile(file) { self.queue.async { self.busy = false; self.process() } }
                    }
                }
            }
        }
    }

    /// The state, about ten times a second, as events; a failed send ends the stream and the connection.
    private func pump() {
        feed = Task { [service, weak self] in
            var feed = EventFeed()
            while !Task.isCancelled, let self {
                if let bytes = feed.next(await service.currentState()) {
                    let ok = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
                        self.connection.send(content: bytes, completion: .contentProcessed { done.resume(returning: $0 == nil) })
                    }
                    if !ok { break }
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            self?.close()
        }
    }

    /// A file's head, then its bytes in 256 KB blocks, each sent once the last has gone, so a long take is never held whole.
    private func sendFile(_ file: RemoteFile, then done: @escaping @Sendable () -> Void) {
        send(file.head(keepAlive: true)) { [self] in
            Task {
                guard let handle = try? FileHandle(forReadingFrom: file.url) else { return close() }
                defer { try? handle.close() }
                do { try handle.seek(toOffset: UInt64(file.offset)) } catch { return close() }
                var left = file.length
                while left > 0 {
                    guard let chunk = try? handle.read(upToCount: Int(min(256 * 1024, left))), !chunk.isEmpty else { return close() }
                    left -= Int64(chunk.count)
                    let ok = await withCheckedContinuation { (finished: CheckedContinuation<Bool, Never>) in
                        connection.send(content: chunk, completion: .contentProcessed { finished.resume(returning: $0 == nil) })
                    }
                    if !ok { return close() }
                }
                done()
            }
        }
    }

    private func send(_ data: Data, then: @escaping @Sendable () -> Void = {}) {
        connection.send(content: data, completion: .contentProcessed { _ in then() })
    }
}
