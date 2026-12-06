// The TLS identity a K7 serves to a phone: a P-256 key and a self-signed certificate made once, kept in the Keychain.
// What a reader gets wrong: the identity is found by the bytes of its certificate, never by a label alone, which can
// return another identity (docs/remote.md); and it is readable after the first unlock, so a locked phone still answers.
import CryptoKit
import Foundation
import RehearsalRemote
import Security

enum RemoteIdentity {
    struct Made {
        let identity: SecIdentity
        let fingerprint: Data
    }

    enum Failure: Error { case key(String), certificate, identity }

    private static let label = "rocks.k7.rec.remote"

    /// The identity kept from an earlier launch, or a new one when there is none or it cannot be read.
    static func load() throws -> Made {
        if let der = storedCertificate(), let identity = identity(matching: der) {
            return Made(identity: identity, fingerprint: CertificateBuilder.fingerprint(der))
        }
        return try create()
    }

    /// Forgets the identity: every phone paired with it must pair again.
    static func forget() {
        for cls in [kSecClassKey, kSecClassCertificate] { SecItemDelete([kSecClass: cls, kSecAttrLabel: label] as CFDictionary) }
    }

    private static func storedCertificate() -> Data? {
        var out: CFTypeRef?
        let query: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecAttrLabel: label, kSecReturnData: true]
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess else { return nil }
        return out as? Data
    }

    private static func identity(matching der: Data) -> SecIdentity? {
        var all: CFTypeRef?
        let query: [CFString: Any] = [kSecClass: kSecClassIdentity, kSecReturnRef: true, kSecMatchLimit: kSecMatchLimitAll]
        guard SecItemCopyMatching(query as CFDictionary, &all) == errSecSuccess, let list = all as? [SecIdentity] else { return nil }
        return list.first { id in
            var cert: SecCertificate?
            return SecIdentityCopyCertificate(id, &cert) == errSecSuccess && cert.map { SecCertificateCopyData($0) as Data } == der
        }
    }

    private static func create() throws -> Made {
        forget()
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256,
            kSecPrivateKeyAttrs: [kSecAttrIsPermanent: true, kSecAttrApplicationTag: Data(label.utf8), kSecAttrLabel: label, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock],
        ]
        var error: Unmanaged<CFError>?
        guard let priv = SecKeyCreateRandomKey(attributes as CFDictionary, &error), let pub = SecKeyCopyPublicKey(priv),
              let point = SecKeyCopyExternalRepresentation(pub, &error) as Data?
        else { throw Failure.key(error?.takeRetainedValue().localizedDescription ?? "no key") }
        let parts = try CertificateBuilder.make(publicKey: point) { tbs in
            var e: Unmanaged<CFError>?
            guard let sig = SecKeyCreateSignature(priv, .ecdsaSignatureMessageX962SHA256, tbs as CFData, &e) as Data? else { throw Failure.key("sign") }
            return sig
        }
        guard let cert = SecCertificateCreateWithData(nil, parts.certificate as CFData) else { throw Failure.certificate }
        let add: [CFString: Any] = [kSecClass: kSecClassCertificate, kSecValueRef: cert, kSecAttrLabel: label, kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlock]
        guard SecItemAdd(add as CFDictionary, nil) == errSecSuccess, let id = identity(matching: parts.certificate) else { throw Failure.identity }
        return Made(identity: id, fingerprint: CertificateBuilder.fingerprint(parts.certificate))
    }
}

/// The controllers a K7 trusts, kept as JSON in the Keychain (token hashes and names only).
final class KeychainControllerVault: ControllerVault, @unchecked Sendable {
    private let secrets: SecretStore
    private let key = "remote.controllers"
    init(secrets: SecretStore = KeychainStore()) { self.secrets = secrets }

    func controllers() -> [PairedController] {
        guard let text = secrets.secret(for: key), let data = text.data(using: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([PairedController].self, from: data)) ?? []
    }

    func save(_ controllers: [PairedController]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        secrets.set((try? encoder.encode(controllers)).map { String(decoding: $0, as: UTF8.self) }, for: key)
    }
}
