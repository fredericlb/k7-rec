// URLSessionTransport.swift: HTTPS to one Android phone, trusted by the fingerprint of its certificate and by nothing else.
// What a reader gets wrong: the system's trust is not asked; a self-signed certificate passes only if its hash is the pinned one.
import CryptoKit
import Foundation
import Security

/// How a connection's certificate is judged: the pinned fingerprint, or (pairing only) accepted and noted.
final class PinDelegate: NSObject, URLSessionDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let pinned: Data?
    private var seenList: [Data] = []

    init(pinned: Data?) { self.pinned = pinned }

    /// The fingerprints seen so far, in order; pairing needs them all to be one.
    var seen: [Data] { lock.lock(); defer { lock.unlock() }; return seenList }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
            let trust = challenge.protectionSpace.serverTrust,
            let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first
        else { return completionHandler(.cancelAuthenticationChallenge, nil) }
        let fingerprint = Data(SHA256.hash(data: SecCertificateCopyData(leaf) as Data))
        lock.lock(); seenList.append(fingerprint); lock.unlock()
        if let pinned, pinned != fingerprint { return completionHandler(.cancelAuthenticationChallenge, nil) }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

public struct URLSessionTransport: PushTransport {
    let base: URL
    let token: String?
    let session: URLSession
    let delegate: PinDelegate

    /// `pinned` nil is for pairing: any certificate is accepted and its fingerprint is read from `seenFingerprints`.
    public init(host: String, port: Int, pinned: Data?, token: String?, requestTimeout: TimeInterval = 30) {
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = host
        parts.port = port
        base = parts.url!
        self.token = token
        delegate = PinDelegate(pinned: pinned)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = requestTimeout
        config.timeoutIntervalForResource = 6 * 3600
        config.waitsForConnectivity = false
        session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    public var seenFingerprints: [Data] { delegate.seen }

    /// A path with every part percent-encoded, as Android decodes it.
    static func encoded(_ path: String) -> String {
        path.split(separator: "/", omittingEmptySubsequences: false).map {
            String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "+;?#%"))) ?? String($0)
        }.joined(separator: "/")
    }

    private func request(_ method: String, _ path: String) -> URLRequest {
        var r = URLRequest(url: URL(string: base.absoluteString + Self.encoded(path))!)
        r.httpMethod = method
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return r
    }

    private func reply(_ data: Data, _ response: URLResponse) -> PushReply {
        let http = response as? HTTPURLResponse
        var headers: [String: String] = [:]
        for (k, v) in http?.allHeaderFields ?? [:] { headers[String(describing: k).lowercased()] = String(describing: v) }
        return PushReply(status: http?.statusCode ?? 0, body: data, headers: headers)
    }

    private func wrap<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch let e as URLError {
            // The pin delegate cancels a challenge whose certificate is not the pinned one; any other failure is the network's.
            if e.code == .cancelled || e.code == .serverCertificateUntrusted { throw PushError.wrongCertificate }
            throw PushError.notReachable("The phone could not be reached. Is its Receive screen open? (\(e.localizedDescription))")
        }
    }

    public func get(_ path: String) async throws -> PushReply {
        try await wrap {
            let (data, response) = try await session.data(for: request("GET", path))
            return reply(data, response)
        }
    }

    public func post(_ path: String, json: Data) async throws -> PushReply {
        try await wrap {
            var r = request("POST", path)
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            let (data, response) = try await session.upload(for: r, from: json)
            return reply(data, response)
        }
    }

    public func put(_ path: String, data: Data) async throws -> PushReply {
        try await wrap {
            let (body, response) = try await session.upload(for: request("PUT", path), from: data)
            return reply(body, response)
        }
    }

    public func put(_ path: String, file: URL, from offset: Int64, total: Int64, sha256: String) async throws -> PushReply {
        try await wrap {
            var r = request("PUT", path)
            r.setValue(sha256, forHTTPHeaderField: "X-Sha256")
            var source = file
            var temp: URL?
            if offset > 0 {
                r.setValue("bytes \(offset)-\(total - 1)/\(total)", forHTTPHeaderField: "Content-Range")
                // Only the tail goes: copied beside, since an upload task sends a whole file or a stream.
                let tail = FileManager.default.temporaryDirectory.appendingPathComponent("push-\(UUID().uuidString)")
                try Self.copyTail(of: file, from: offset, to: tail)
                source = tail
                temp = tail
            }
            defer { if let temp { try? FileManager.default.removeItem(at: temp) } }
            let (body, response) = try await session.upload(for: r, fromFile: source)
            return reply(body, response)
        }
    }

    static func copyTail(of file: URL, from offset: Int64, to dest: URL) throws {
        let input = try FileHandle(forReadingFrom: file)
        defer { try? input.close() }
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let output = try FileHandle(forWritingTo: dest)
        defer { try? output.close() }
        try input.seek(toOffset: UInt64(offset))
        while let chunk = try input.read(upToCount: 1 << 20), !chunk.isEmpty { try output.write(contentsOf: chunk) }
    }
}
