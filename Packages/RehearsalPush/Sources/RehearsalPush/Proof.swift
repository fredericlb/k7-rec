// Proof.swift: the pairing proof and the hashes of docs/push.md; both sides of the wire must agree on these bytes.
import CryptoKit
import Foundation

public enum PushProof {
    /// HMAC-SHA256 keyed by the code's ASCII bytes over the fingerprint bytes the iPhone saw, in lower-case hex.
    public static func proof(code: String, fingerprint: Data) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: fingerprint, using: SymmetricKey(data: Data(code.utf8)))
        return hex(Data(mac))
    }

    public static func sha256(_ data: Data) -> String { hex(Data(SHA256.hash(data: data))) }

    /// SHA-256 of a file, read in blocks.
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hex(Data(hasher.finalize()))
    }

    static func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
}
