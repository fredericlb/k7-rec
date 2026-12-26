// The receiving side of docs/push.md, free of sockets: a request's head and its body in, a status and a body out.
// What a reader gets wrong: a file's body is written as it arrives, every other body is held whole and bounded.
import Foundation
import RehearsalRemote

public struct ReceiveReply: Sendable, Equatable {
    public var status: Int
    public var body = Data()
    public var headers: [String: String] = [:]
}

/// One request's body as it arrives; `end` gives the answer.
public final class ReceiveBody {
    static let maxHeld = 32 * 1024 * 1024
    private var held = Data()
    private var file: FileHandle?
    private var reply: ReceiveReply?
    private var finish: ((Data) -> ReceiveReply)?

    init(reply: ReceiveReply) { self.reply = reply }
    init(finish: @escaping (Data) -> ReceiveReply) { self.finish = finish }
    init(file: FileHandle, finish: @escaping (Data) -> ReceiveReply) { (self.file, self.finish) = (file, finish) }

    public func write(_ chunk: Data) {
        guard reply == nil else { return }
        if let file {
            if (try? file.write(contentsOf: chunk)) == nil { reply = ReceiveReply(status: 500) }
        } else if held.count + chunk.count > Self.maxHeld { reply = ReceiveReply(status: 413) } else { held.append(chunk) }
    }

    public func end() -> ReceiveReply {
        try? file?.close()
        return reply ?? finish?(held) ?? ReceiveReply(status: 500)
    }
}

public struct ReceiveService: Sendable {
    public let library: ReceiveLibrary
    public let pairing: RemotePairing
    let changed: @Sendable () -> Void

    public init(library: ReceiveLibrary, pairing: RemotePairing, changed: @escaping @Sendable () -> Void = {}) {
        (self.library, self.pairing, self.changed) = (library, pairing, changed)
    }

    /// `path` is percent-decoded, header names are lower-case.
    public func begin(method: String, path: String, headers: [String: String]) -> ReceiveBody {
        if method == "POST", path == "/pair" { return ReceiveBody { pair($0) } }
        let token = headers["authorization"].flatMap { $0.hasPrefix("Bearer ") ? String($0.dropFirst(7)) : nil }
        guard pairing.authorize(token) != nil else { return ReceiveBody(reply: ReceiveReply(status: 401)) }
        switch method {
        case "GET" where path == "/manifest":
            return ReceiveBody(reply: ReceiveReply(status: 200, body: library.manifest(), headers: ["Content-Type": "application/json"]))
        case "PUT" where path.hasPrefix("/records/"):
            let name = String(path.dropFirst(9))
            guard ReceiveLibrary.validRecord(name) else { return ReceiveBody(reply: ReceiveReply(status: 400)) }
            return ReceiveBody { data in
                let ok = library.putRecord(name, data)
                if ok { changed() }
                return ReceiveReply(status: ok ? 204 : 422)
            }
        case "PUT" where path.hasPrefix("/files/"):
            return file(String(path.dropFirst(7)).precomposedStringWithCanonicalMapping, headers)
        case "POST" where path == "/commit":
            return ReceiveBody { commit($0) }
        default:
            return ReceiveBody(reply: ReceiveReply(status: 404))
        }
    }

    private func pair(_ data: Data) -> ReceiveReply {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let proof = json?["proof"] as? String, let made = pairing.pair(proof: proof, name: "iPhone"),
              let body = try? JSONSerialization.data(withJSONObject: ["token": made.token]) else { return ReceiveReply(status: 401) }
        changed()
        return ReceiveReply(status: 200, body: body, headers: ["Content-Type": "application/json"])
    }

    private func file(_ path: String, _ headers: [String: String]) -> ReceiveBody {
        func refuse(_ status: Int, _ extra: [String: String] = [:]) -> ReceiveBody { ReceiveBody(reply: ReceiveReply(status: status, headers: extra)) }
        guard ReceiveLibrary.validPath(path), let hash = headers["x-sha256"]?.lowercased(), hash.count == 64 else { return refuse(400) }
        // `bytes from-last/total`; without it the file is sent whole.
        let range = headers["content-range"].map { $0.split(whereSeparator: { " -/".contains($0) }).dropFirst().compactMap { Int64($0) } }
        if let range, range.count != 3 { return refuse(400) }
        let start = range?[0] ?? 0, held = library.heldBytes(path)
        if range != nil, start != held { return refuse(416, ["X-Partial-Size": String(held)]) }
        let part = library.partURL(path)
        do {
            try FileManager.default.createDirectory(at: part.deletingLastPathComponent(), withIntermediateDirectories: true)
            if start == 0 { try Data().write(to: part) }
            let handle = try FileHandle(forWritingTo: part)
            try handle.seekToEnd()
            return ReceiveBody(file: handle) { _ in ReceiveReply(status: library.finish(path, hash: hash) ? 204 : 409) }
        } catch { return refuse(500) }
    }

    private func commit(_ data: Data) -> ReceiveReply {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard let records = json?["records"] as? [String], let files = json?["files"] as? [String] else { return ReceiveReply(status: 400) }
        let gone = library.commit(records: Set(records), files: Set(files.map(\.precomposedStringWithCanonicalMapping)))
        changed()
        let body = try? JSONSerialization.data(withJSONObject: ["removedRecords": gone.records, "removedFiles": gone.files])
        return ReceiveReply(status: 200, body: body ?? Data(), headers: ["Content-Type": "application/json"])
    }
}
