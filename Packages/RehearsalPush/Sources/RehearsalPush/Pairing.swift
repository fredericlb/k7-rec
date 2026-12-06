// Pairing.swift: the first meeting with a phone: its fingerprint, then the proof of the code, then a token.
// What a reader gets wrong: the proof covers the fingerprint seen on THIS connection, so another certificate cannot pair.
import Foundation

public struct PairedDevice: Codable, Equatable, Sendable {
    public var host: String
    public var port: Int
    public var fingerprint: Data
    public var token: String
    public var name: String
    /// The Bonjour name the phone was found under, when it was; its address is then looked up again at each send.
    public var service: String?

    public init(host: String, port: Int, fingerprint: Data, token: String, name: String, service: String? = nil) {
        (self.host, self.port, self.fingerprint, self.token, self.name, self.service) = (host, port, fingerprint, token, name, service)
    }

    public var transport: URLSessionTransport {
        URLSessionTransport(host: host, port: port, pinned: fingerprint, token: token)
    }
}

public enum Pairing {
    public static func pair(host: String, port: Int, code: String, name: String, service: String? = nil) async throws -> PairedDevice {
        // A pairing that gets no answer in 12 seconds is over: the phone may be in sight but cut off from this network.
        let capture = URLSessionTransport(host: host, port: port, pinned: nil, token: nil, requestTimeout: 12)
        // Any request shows the certificate; the answer (a 401) is not used.
        _ = try await capture.get("/manifest")
        guard let fingerprint = capture.seenFingerprints.first else { throw PushError.wrongCertificate }
        let body = try JSONSerialization.data(withJSONObject: ["proof": PushProof.proof(code: code, fingerprint: fingerprint)])
        let reply = try await capture.post("/pair", json: body)
        // A connection that showed another certificate meanwhile is not the one the proof was made for.
        guard Set(capture.seenFingerprints).count == 1 else { throw PushError.wrongCertificate }
        guard reply.status == 200 else { throw reply.status == 401 ? PushError.unauthorized : PushError.refused(status: reply.status, what: "pair") }
        guard let json = (try? JSONSerialization.jsonObject(with: reply.body)) as? [String: Any], let token = json["token"] as? String
        else { throw PushError.badAnswer }
        return PairedDevice(host: host, port: port, fingerprint: fingerprint, token: token, name: name, service: service)
    }
}
