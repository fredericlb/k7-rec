// Transport.swift: the calls a push makes, behind a protocol so the order and the retries test against a fake.
import Foundation

public struct PushReply: Sendable {
    public var status: Int
    public var body: Data
    /// Lower-case names.
    public var headers: [String: String]
    public init(status: Int, body: Data = Data(), headers: [String: String] = [:]) {
        (self.status, self.body, self.headers) = (status, body, headers)
    }
}

public enum PushError: Error, Equatable, Sendable {
    case unauthorized
    case refused(status: Int, what: String)
    case badAnswer
    case wrongCertificate
    case notReachable(String)
}

public protocol PushTransport: Sendable {
    func get(_ path: String) async throws -> PushReply
    func post(_ path: String, json: Data) async throws -> PushReply
    /// A record's bytes.
    func put(_ path: String, data: Data) async throws -> PushReply
    /// `file` from `offset` to its end; the whole file's size and hash are announced (docs/push.md).
    func put(_ path: String, file: URL, from offset: Int64, total: Int64, sha256: String) async throws -> PushReply
}
