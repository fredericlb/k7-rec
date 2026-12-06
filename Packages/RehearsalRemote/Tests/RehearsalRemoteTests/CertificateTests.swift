// The certificate the K7 serves: the bytes must be one a system reads, signed by the key it names, stable to pin.
import CryptoKit
import Foundation
import Security
import Testing

@testable import RehearsalRemote

@Suite struct CertificateTests {
    private let key = P256.Signing.PrivateKey()

    private func make(now: Date = Date()) throws -> CertificateBuilder.Parts {
        try CertificateBuilder.make(publicKey: key.publicKey.x963Representation, now: now) { tbs in
            try key.signature(for: tbs).derRepresentation
        }
    }

    @Test func appleReadsTheCertificateAndItsSubject() throws {
        let parts = try make()
        let cert = try #require(SecCertificateCreateWithData(nil, parts.certificate as CFData))
        #expect(SecCertificateCopySubjectSummary(cert) as String? == "K7 REC remote")
        #expect(SecCertificateCopyKey(cert) != nil)
    }

    @Test func theSignatureIsTheKeysOverTheToBeSignedBytes() throws {
        let parts = try make()
        let signature = try P256.Signing.ECDSASignature(derRepresentation: parts.signature)
        #expect(key.publicKey.isValidSignature(signature, for: parts.tbs))
        #expect(!key.publicKey.isValidSignature(signature, for: parts.tbs + Data([0])))
    }

    @Test func theCertificateEmbedsTheKeyItWasMadeFor() throws {
        let parts = try make()
        let cert = try #require(SecCertificateCreateWithData(nil, parts.certificate as CFData))
        let embedded = try #require(SecCertificateCopyKey(cert))
        let external = try #require(SecKeyCopyExternalRepresentation(embedded, nil) as Data?)
        #expect(external == key.publicKey.x963Representation)
    }

    @Test func theFingerprintIsTheSHA256OfTheDERAndStableForTheSameBytes() throws {
        let parts = try make()
        #expect(CertificateBuilder.fingerprint(parts.certificate) == Data(SHA256.hash(data: parts.certificate)))
        #expect(CertificateBuilder.fingerprint(parts.certificate).count == 32)
    }

    @Test func twoCertificatesFromTheSameKeyDifferByTheirSerial() throws {
        #expect(try make().certificate != make().certificate)
        let a = try CertificateBuilder.make(publicKey: key.publicKey.x963Representation, now: Date(timeIntervalSince1970: 0), serial: Array(repeating: 1, count: 8)) { _ in Data([0x30, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01]) }
        let b = try CertificateBuilder.make(publicKey: key.publicKey.x963Representation, now: Date(timeIntervalSince1970: 0), serial: Array(repeating: 1, count: 8)) { _ in Data([0x30, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01]) }
        #expect(a.certificate == b.certificate, "the same inputs give the same bytes")
    }

    @Test func aSerialWithItsTopBitSetIsMadePositive() throws {
        let parts = try CertificateBuilder.make(publicKey: key.publicKey.x963Representation, serial: [0xFF, 1, 2, 3, 4, 5, 6, 7]) { _ in Data([0x30, 0x06, 0x02, 0x01, 0x01, 0x02, 0x01, 0x01]) }
        #expect(SecCertificateCreateWithData(nil, parts.certificate as CFData) != nil)
    }
}
