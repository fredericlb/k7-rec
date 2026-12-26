// The push to the user's receivers (Android, Apple TV): finding one, pairing once, sending the library (docs/push.md).
// What a reader gets wrong: an empty or unopened library is never pushed, since the commit would empty the receiver.
import Foundation
import Network
import Observation
import RehearsalPush

struct FoundPhone: Identifiable, Equatable {
    let name: String
    let endpoint: NWEndpoint
    var id: String { name }
}

/// Hashes of files by size and modification time, kept in UserDefaults so only a changed file is read again.
final class DefaultsHashCache: FileHashCache, @unchecked Sendable {
    private let lock = NSLock()
    private let defaults: UserDefaults
    private var values: [String: String]
    private let key = "push.hashes"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        values = defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    private func k(_ p: String, _ s: Int64, _ m: Double) -> String { "\(p)|\(s)|\(m)" }
    func hash(path: String, size: Int64, modified: Double) -> String? { lock.withLock { values[k(path, size, modified)] } }
    func store(_ hash: String, path: String, size: Int64, modified: Double) { lock.withLock { values[k(path, size, modified)] = hash } }

    /// Keeps only the entries of files that still exist, then writes them.
    func save(keeping files: Set<String>) {
        lock.withLock {
            values = values.filter { files.contains(String($0.key.split(separator: "|", maxSplits: 1)[0])) }
            defaults.set(values, forKey: key)
        }
    }
}

@Observable @MainActor
final class AndroidPush {
    /// Every receiver paired with, in the order they were.
    private(set) var paired: [PairedDevice] = []
    private(set) var found: [FoundPhone] = []
    private(set) var busy = false
    private(set) var failure: String?
    /// What the last send did, or how far the running one is.
    private(set) var status = ""
    var address = ""
    var code = ""

    @ObservationIgnored private let secrets: SecretStore
    @ObservationIgnored private let root: URL
    @ObservationIgnored private let records: @Sendable () async throws -> [String: Data]
    @ObservationIgnored private let cache = DefaultsHashCache()
    @ObservationIgnored private var browser: NWBrowser?
    private static let key = "androidPush.devices"
    /// Where the one receiver of an earlier version was kept.
    private static let oldKey = "androidPush.device"

    init(secrets: SecretStore = MemorySecrets(), root: URL = FileManager.default.temporaryDirectory,
         records: @escaping @Sendable () async throws -> [String: Data] = { throw PushFailure.libraryNotOpen }) {
        (self.secrets, self.root, self.records) = (secrets, root, records)
        (code, address) = (DebugLaunch.pushCode, DebugLaunch.pushAddress)
        func stored<T: Decodable>(_ key: String) -> T? {
            secrets.secret(for: key).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        paired = stored(Self.key) ?? (stored(Self.oldKey) as PairedDevice?).map { [$0] } ?? []
    }

    enum PushFailure: Error { case libraryNotOpen, nothingToSend }

    // MARK: finding the phone

    func startBrowsing() {
        guard browser == nil else { return }
        let b = NWBrowser(for: .bonjour(type: "_k7rec._tcp", domain: nil), using: .tcp)
        b.browseResultsChangedHandler = { [weak self] results, _ in
            let phones = results.compactMap { r -> FoundPhone? in
                if case let .service(name, _, _, _) = r.endpoint { FoundPhone(name: name, endpoint: r.endpoint) } else { nil }
            }.sorted { $0.name < $1.name }
            Task { @MainActor in self?.found = phones }
        }
        b.start(queue: .main)
        browser = b
    }

    func stopBrowsing() {
        browser?.cancel()
        browser = nil
    }

    // MARK: pairing

    /// Pairs with a phone found by Bonjour.
    func pair(_ phone: FoundPhone) async {
        await run("Pairing") {
            let (host, port) = try await Self.resolve(phone.endpoint)
            try await self.finishPairing(host: host, port: port, name: phone.name, service: phone.name)
        }
    }

    /// Pairs with a typed `host:port`, for a network without Bonjour.
    func pairTyped() async {
        await run("Pairing") {
            let parts = self.address.trimmingCharacters(in: .whitespaces).split(separator: ":")
            guard parts.count == 2, let port = Int(parts[1]), (1...65535).contains(port) else {
                throw PushError.notReachable("Type the address as host:port, as the phone shows it.")
            }
            try await self.finishPairing(host: String(parts[0]), port: port, name: String(parts[0]))
        }
    }

    private func finishPairing(host: String, port: Int, name: String, service: String? = nil) async throws {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else { throw PushError.notReachable("Type the 6 digits the phone shows.") }
        let device = try await Pairing.pair(host: host, port: port, code: digits, name: name, service: service)
        keep(device)
        code = ""
        status = "Paired with \(name)."
    }

    /// The same receiver (its certificate) paired again takes its own place.
    func keep(_ device: PairedDevice) {
        if let i = paired.firstIndex(where: { $0.fingerprint == device.fingerprint }) { paired[i] = device } else { paired.append(device) }
        save()
    }

    func forget(_ device: PairedDevice) {
        paired.removeAll { $0.fingerprint == device.fingerprint }
        save()
        status = ""
        failure = nil
    }

    private func save() {
        secrets.set(nil, for: Self.oldKey)
        let data = paired.isEmpty ? nil : try? JSONEncoder().encode(paired)
        secrets.set(data.map { String(decoding: $0, as: UTF8.self) }, for: Self.key)
    }

    // MARK: sending

    func send(to target: PairedDevice) async {
        var device = target
        await run("Sending", to: target) {
            // A phone found by Bonjour may have another address now; one not in sight keeps the saved one.
            if let name = device.service, let phone = self.found.first(where: { $0.name == name }),
               let (host, port) = try? await Self.resolve(phone.endpoint) {
                device.host = host
                device.port = port
            }
            let rows = try await self.records()
            let root = self.root, cache = self.cache
            let scan = try await Task.detached { try LibraryScan.scan(root: root, cache: cache) }.value
            cache.save(keeping: Set(scan.files.keys))
            guard !rows.isEmpty || !scan.files.isEmpty else { throw PushFailure.nothingToSend }
            let result = try await Pusher(transport: device.transport).run(records: rows, files: scan.files) { p in
                Task { @MainActor in self.status = Self.describe(p) }
            }
            var text = "Sent to \(device.name): \(result.recordsSent) records and \(result.filesSent) files."
            if result.removedRecords + result.removedFiles > 0 { text += " It dropped \(result.removedRecords + result.removedFiles) it no longer needs." }
            if scan.notDownloaded > 0 { text += " \(scan.notDownloaded) files still in iCloud were left out." }
            self.status = text
        }
    }

    private static func describe(_ p: PushProgress) -> String {
        let mb = { (n: Int64) in String(format: "%.1f", Double(n) / 1_048_576) }
        return "Sending \(mb(p.sentBytes)) of \(mb(p.totalBytes)) MB"
    }

    private func run(_ what: String, to target: PairedDevice? = nil, _ work: @escaping () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        failure = nil
        status = what + "…"
        do { try await work() } catch {
            status = ""
            failure = Self.message(error)
            if case PushError.unauthorized = error, let target { forget(target); failure = "\(target.name) forgot this iPhone. Pair again." }
        }
        busy = false
    }

    private static func message(_ error: Error) -> String {
        switch error {
        case PushFailure.libraryNotOpen: "The library could not be opened, so nothing is sent."
        case PushFailure.nothingToSend: "The library is empty, so nothing is sent."
        case PushError.unauthorized: "The code was wrong, or it was used already. Ask for a new one on the other screen."
        case PushError.wrongCertificate: "This is not the device that was paired."
        case PushError.notReachable(let why): why
        case PushError.refused(let status, let what): "The receiver refused \(what) (\(status))."
        case PushError.badAnswer: "The receiver's answer was not understood."
        default: error.localizedDescription
        }
    }

    // MARK: Bonjour to host and port

    /// The IPv4 address and port a Bonjour service answers on.
    nonisolated static func resolve(_ endpoint: NWEndpoint) async throws -> (String, Int) {
        let params = NWParameters.tcp
        (params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options)?.version = .v4
        let connection = NWConnection(to: endpoint, using: params)
        return try await withCheckedThrowingContinuation { (done: CheckedContinuation<(String, Int), Error>) in
            let once = Once()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if case let .hostPort(host, port)? = connection.currentPath?.remoteEndpoint, once.first() {
                        let text = "\(host)".split(separator: "%").first.map(String.init) ?? "\(host)"
                        done.resume(returning: (text, Int(port.rawValue)))
                    } else if once.first() { done.resume(throwing: PushError.notReachable("The phone could not be found.")) }
                    connection.cancel()
                case .failed, .waiting:
                    if once.first() { done.resume(throwing: PushError.notReachable("The phone could not be found. Is it on the same Wi-Fi?")) }
                    connection.cancel()
                default: break
                }
            }
            connection.start(queue: .global())
            // A phone seen by Bonjour but not reachable by TCP (a VPN on it, a router that isolates clients) never answers.
            DispatchQueue.global().asyncAfter(deadline: .now() + 8) {
                if once.first() {
                    done.resume(throwing: PushError.notReachable("The phone is in sight but does not answer. If it runs a VPN, its replies cannot reach this network: exclude K7 REC from the VPN or turn it off."))
                    connection.cancel()
                }
            }
        }
    }

    private final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false
        func first() -> Bool { lock.withLock { defer { used = true }; return !used } }
    }
}
