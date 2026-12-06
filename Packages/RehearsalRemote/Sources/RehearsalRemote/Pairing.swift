// Pairing.swift: the code the K7 shows, the proof the phone answers with, and the controllers that earned a token.
// What a reader gets wrong: the proof covers the fingerprint the phone SAW; a man in the middle shows another one.
// A token is kept as its hash only, so the list of controllers cannot be turned back into a way in.
import CryptoKit
import Foundation

/// A phone allowed to drive this K7.
public struct PairedController: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var tokenHash: String
    public var pairedAt: Date

    public init(id: String, name: String, tokenHash: String, pairedAt: Date) {
        (self.id, self.name, self.tokenHash, self.pairedAt) = (id, name, tokenHash, pairedAt)
    }
}

/// Where paired controllers are kept; the app puts them in the Keychain, tests in memory.
public protocol ControllerVault: Sendable {
    func controllers() -> [PairedController]
    func save(_ controllers: [PairedController])
}

public final class MemoryVault: ControllerVault, @unchecked Sendable {
    private let lock = NSLock()
    private var list: [PairedController] = []
    public init() {}
    public func controllers() -> [PairedController] { lock.withLock { list } }
    public func save(_ controllers: [PairedController]) { lock.withLock { list = controllers } }
}

public final class RemotePairing: @unchecked Sendable {
    public static let maxFailures = 5

    private let fingerprint: Data
    private let vault: ControllerVault
    private let lock = NSLock()
    private let digits: @Sendable () -> Int
    private let now: @Sendable () -> Date
    private var current: String?
    private var failures = 0

    public init(
        fingerprint: Data, vault: ControllerVault,
        digits: @escaping @Sendable () -> Int = { Int.random(in: 0..<1_000_000) },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        (self.fingerprint, self.vault, self.digits, self.now) = (fingerprint, vault, digits, now)
    }

    /// HMAC-SHA256 keyed by the code's ASCII bytes over the fingerprint bytes, in lower-case hex (docs/push.md).
    public static func proof(code: String, fingerprint: Data) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: fingerprint, using: SymmetricKey(data: Data(code.utf8)))
        return Data(mac).map { String(format: "%02x", $0) }.joined()
    }

    static func hash(_ token: String) -> String { SHA256.hash(data: Data(token.utf8)).map { String(format: "%02x", $0) }.joined() }

    /// The code now on show, nil when none is open.
    public var code: String? { lock.withLock { current } }

    /// A fresh code, good for one pairing; a used or locked one is replaced by calling this again.
    @discardableResult
    public func newCode() -> String {
        lock.withLock {
            failures = 0
            let code = String(format: "%06d", digits())
            current = code
            return code
        }
    }

    public func closeCode() { lock.withLock { current = nil } }

    /// The token a good proof earns, with the controller made for it; a code works once and five wrong proofs lock it.
    public func pair(proof: String, name: String) -> (token: String, controller: PairedController)? {
        lock.withLock {
            guard let code = current else { return nil }
            let expected = Self.proof(code: code, fingerprint: fingerprint)
            guard Data(expected.utf8) == Data(proof.lowercased().utf8) else {
                failures += 1
                if failures >= Self.maxFailures { current = nil }
                return nil
            }
            current = nil
            let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
            let controller = PairedController(id: UUID().uuidString, name: name.isEmpty ? "Phone" : name, tokenHash: Self.hash(token), pairedAt: now())
            vault.save(vault.controllers() + [controller])
            return (token, controller)
        }
    }

    /// The controller a token belongs to, nil for a token this K7 does not know.
    public func authorize(_ token: String?) -> PairedController? {
        guard let token else { return nil }
        let h = Self.hash(token)
        return vault.controllers().first { Data($0.tokenHash.utf8) == Data(h.utf8) }
    }

    public func revoke(id: String) { vault.save(vault.controllers().filter { $0.id != id }) }
    public func revokeAll() { vault.save([]) }
}
