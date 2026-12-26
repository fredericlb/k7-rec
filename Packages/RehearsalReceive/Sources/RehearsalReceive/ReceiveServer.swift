// The sockets of the receiver: an NWListener (TLS in the app, plain in tests) feeding ReceiveService, one request at a time.
// What a reader gets wrong: a body is never chunked here, its Content-Length says where the next request starts.
import Foundation
import Network
import RehearsalRemote

public final class ReceiveServer: Sendable {
    private let listener: NWListener
    private let service: ReceiveService

    public init(service: ReceiveService, parameters: NWParameters, port: NWEndpoint.Port = .any, bonjour: NWListener.Service? = nil) throws {
        self.service = service
        listener = try NWListener(using: parameters, on: port)
        listener.service = bonjour
    }

    /// The port it listens on, once it does.
    public func start() async throws -> Int {
        let service = service
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global(qos: .userInitiated))
            Task { await Self.serve(connection, service) }
        }
        let states = AsyncStream<NWListener.State> { out in listener.stateUpdateHandler = { out.yield($0) } }
        listener.start(queue: .global(qos: .userInitiated))
        for await state in states {
            if case .ready = state { return Int(listener.port?.rawValue ?? 0) }
            if case .failed(let error) = state { throw error }
            if case .cancelled = state { break }
        }
        throw CancellationError()
    }

    public func stop() { listener.cancel() }

    private static func serve(_ connection: NWConnection, _ service: ReceiveService) async {
        defer { connection.cancel() }
        var buffer = Data()
        let end = Data("\r\n\r\n".utf8)
        while true {
            while buffer.range(of: end) == nil {
                guard buffer.count <= HTTPParser.maxHead, let more = await read(connection) else { return }
                buffer.append(more)
            }
            guard let split = buffer.range(of: end), let head = Head(String(decoding: buffer[..<split.lowerBound], as: UTF8.self)) else { return }
            buffer = Data(buffer[split.upperBound...])
            if head.headers["expect"]?.lowercased() == "100-continue" { await send(connection, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8)) }
            let body = service.begin(method: head.method, path: head.path, headers: head.headers)
            var left = head.length
            while left > 0 {
                if buffer.isEmpty { guard let more = await read(connection) else { return }; buffer = more }
                let chunk = Data(buffer.prefix(left))
                body.write(chunk)
                left -= chunk.count
                buffer = Data(buffer.dropFirst(chunk.count))
            }
            let reply = body.end()
            await send(connection, HTTPResponse(status: reply.status, headers: reply.headers, body: reply.body).serialized())
        }
    }

    private static func read(_ connection: NWConnection) async -> Data? {
        await withCheckedContinuation { done in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { data, _, _, _ in
                done.resume(returning: data?.isEmpty == false ? data : nil)
            }
        }
    }

    private static func send(_ connection: NWConnection, _ data: Data) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            connection.send(content: data, completion: .contentProcessed { _ in done.resume() })
        }
    }

    private struct Head {
        let method, path: String
        var headers: [String: String] = [:]
        let length: Int

        init?(_ text: String) {
            let lines = text.components(separatedBy: "\r\n")
            let first = lines[0].split(separator: " ")
            guard first.count == 3, let decoded = String(first[1]).removingPercentEncoding else { return nil }
            (method, path) = (String(first[0]), decoded)
            for line in lines.dropFirst() {
                guard let colon = line.firstIndex(of: ":") else { return nil }
                headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            }
            length = headers["content-length"].flatMap { Int($0) } ?? 0
            guard length >= 0, headers["transfer-encoding"] == nil else { return nil }
        }
    }
}
