// HTTP.swift: a small HTTP/1.1 reader and writer over bytes, and the server-sent events a state stream is made of.
// What a reader gets wrong: the parser takes a growing buffer and says how much it used, so the transport owns the sockets.
import Foundation

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    /// The path, percent-decoded, without its query.
    public var path: String
    public var query: [String: String]
    /// Lower-case names.
    public var headers: [String: String]
    public var body: Data

    public init(method: String, path: String, query: [String: String] = [:], headers: [String: String] = [:], body: Data = Data()) {
        (self.method, self.path, self.query, self.headers, self.body) = (method, path, query, headers, body)
    }

    public var bearer: String? {
        guard let h = headers["authorization"], h.hasPrefix("Bearer ") else { return nil }
        return String(h.dropFirst(7)).trimmingCharacters(in: .whitespaces)
    }
}

public enum HTTPParse: Equatable, Sendable {
    case needMore
    case request(HTTPRequest, consumed: Int)
    /// The connection is answered with this status and closed.
    case failure(status: Int)
}

public enum HTTPParser {
    public static let maxHead = 16 * 1024
    public static let maxBody = 64 * 1024

    public static func parse(_ buffer: Data) -> HTTPParse {
        let end = Data("\r\n\r\n".utf8)
        guard let split = buffer.range(of: end) else { return buffer.count > maxHead ? .failure(status: 431) : .needMore }
        guard split.lowerBound <= maxHead, let head = String(data: buffer[..<split.lowerBound], encoding: .isoLatin1) else { return .failure(status: 431) }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return .failure(status: 400) }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), colon != line.startIndex else { return .failure(status: 400) }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        if headers["transfer-encoding"] != nil { return .failure(status: 501) }
        let length = headers["content-length"].flatMap { Int($0) } ?? 0
        guard length >= 0 else { return .failure(status: 400) }
        guard length <= maxBody else { return .failure(status: 413) }
        let bodyStart = split.upperBound
        guard buffer.count - bodyStart >= length else { return .needMore }
        let target = String(parts[1])
        let (rawPath, rawQuery) = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).map(String.init).pair
        guard let path = rawPath.removingPercentEncoding else { return .failure(status: 400) }
        var query: [String: String] = [:]
        for item in (rawQuery ?? "").split(separator: "&") {
            let kv = item.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if let k = kv.first?.removingPercentEncoding, !k.isEmpty { query[k] = kv.count > 1 ? (kv[1].removingPercentEncoding ?? "") : "" }
        }
        let request = HTTPRequest(method: String(parts[0]), path: path, query: query, headers: headers, body: Data(buffer[bodyStart..<(bodyStart + length)]))
        return .request(request, consumed: bodyStart + length)
    }
}

private extension Array where Element == String {
    var pair: (String, String?) { (self[0], count > 1 ? self[1] : nil) }
}

public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        (self.status, self.headers, self.body) = (status, headers, body)
    }

    public static func json<T: Encodable>(_ value: T) -> HTTPResponse { json(200, value) }

    public static func json<T: Encodable>(_ status: Int, _ value: T) -> HTTPResponse {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return HTTPResponse(status: status, headers: ["Content-Type": "application/json"], body: (try? encoder.encode(value)) ?? Data("{}".utf8))
    }

    public static func error(_ status: Int, _ code: String, _ message: String) -> HTTPResponse {
        json(status, ["error": code, "message": message])
    }

    static let reasons = [
        200: "OK", 204: "No Content", 206: "Partial Content", 416: "Range Not Satisfiable", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden", 404: "Not Found",
        405: "Method Not Allowed", 409: "Conflict", 413: "Payload Too Large", 422: "Unprocessable Content",
        431: "Request Header Fields Too Large", 500: "Internal Server Error", 501: "Not Implemented",
    ]

    /// The head of an answer whose body the transport sends itself, `contentLength` bytes long.
    public static func head(status: Int, headers: [String: String], contentLength: Int64, keepAlive: Bool) -> Data {
        var head = "HTTP/1.1 \(status) \(reasons[status] ?? "Status")\r\nContent-Length: \(contentLength)\r\nConnection: \(keepAlive ? "keep-alive" : "close")\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
        return Data((head + "\r\n").utf8)
    }

    public func serialized(keepAlive: Bool = true) -> Data {
        var head = "HTTP/1.1 \(status) \(Self.reasons[status] ?? "Status")\r\nContent-Length: \(body.count)\r\nConnection: \(keepAlive ? "keep-alive" : "close")\r\n"
        for (k, v) in headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
        return Data((head + "\r\n").utf8) + body
    }
}

/// The three kinds of bytes of a `text/event-stream` answer: its head, an event, and a comment that keeps it alive.
public enum SSE {
    public static let head = Data("HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-cache\r\nConnection: close\r\n\r\n".utf8)
    public static let heartbeat = Data(":\n\n".utf8)

    public static func event(name: String, json: Data, id: Int) -> Data {
        Data("id: \(id)\nevent: \(name)\ndata: ".utf8) + json + Data("\n\n".utf8)
    }
}
