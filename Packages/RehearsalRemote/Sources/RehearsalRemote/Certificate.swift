// Certificate.swift: a self-signed P-256 X.509 certificate in DER, since Apple has no public call that makes one.
// What a reader gets wrong: this only writes the bytes; the key lives in the Keychain and signs through `sign`, and the
// phone trusts the certificate by its fingerprint alone, so no name, extension or chain matters (docs/remote.md).
import CryptoKit
import Foundation

public enum CertificateBuilder {
    public struct Parts: Sendable {
        /// What was signed, for a test to check the signature against.
        public var tbs: Data
        public var signature: Data
        public var certificate: Data
    }

    static func der(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        let n = content.count
        let length: [UInt8] = n < 128 ? [UInt8(n)] : n < 256 ? [0x81, UInt8(n)] : [0x82, UInt8(n >> 8), UInt8(n & 0xFF)]
        return [tag] + length + content
    }

    static func seq(_ parts: [UInt8]...) -> [UInt8] { der(0x30, parts.flatMap { $0 }) }

    static let ecdsaSHA256: [UInt8] = [0x06, 0x08, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02]
    static let ecPublicKey: [UInt8] = [0x06, 0x07, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01]
    static let prime256v1: [UInt8] = [0x06, 0x08, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07]
    static let commonName: [UInt8] = [0x06, 0x03, 0x55, 0x04, 0x03]

    static func name(_ cn: String) -> [UInt8] { seq(der(0x31, seq(commonName, der(0x0C, Array(cn.utf8))))) }

    /// A UTCTime, which reads years 1950 to 2049.
    static func utc(_ date: Date) -> [UInt8] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let text = String(format: "%02d%02d%02d%02d%02d%02dZ", c.year! % 100, c.month!, c.day!, c.hour!, c.minute!, c.second!)
        return der(0x17, Array(text.utf8))
    }

    /// `publicKey` is the 65 bytes of an uncompressed P-256 point (04 || X || Y); `sign` returns an ECDSA signature in DER.
    public static func make(
        publicKey: Data, commonName cn: String = "K7 REC remote", now: Date = Date(), years: Int = 20,
        serial: [UInt8]? = nil, sign: (Data) throws -> Data
    ) throws -> Parts {
        precondition(publicKey.count == 65 && publicKey.first == 0x04, "an uncompressed P-256 point")
        var number = serial ?? (0..<8).map { _ in UInt8.random(in: 0...255) }
        number[0] &= 0x7F
        if number[0] == 0 { number[0] = 1 }
        let spki = seq(seq(ecPublicKey, prime256v1), der(0x03, [0x00] + [UInt8](publicKey)))
        let notAfter = now.addingTimeInterval(Double(years) * 365 * 86_400)
        let tbs = Data(seq(
            [0xA0, 0x03, 0x02, 0x01, 0x02], der(0x02, number), seq(ecdsaSHA256), name(cn),
            seq(utc(now.addingTimeInterval(-86_400)), utc(notAfter)), name(cn), spki))
        let signature = try sign(tbs)
        let certificate = Data(seq([UInt8](tbs), seq(ecdsaSHA256), der(0x03, [0x00] + [UInt8](signature))))
        return Parts(tbs: tbs, signature: signature, certificate: certificate)
    }

    /// The SHA-256 of a certificate's DER: what a phone pins and a pairing proof covers.
    public static func fingerprint(_ certificate: Data) -> Data { Data(SHA256.hash(data: certificate)) }
}
