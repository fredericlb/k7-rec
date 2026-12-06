// Pusher.swift: runs a plan over a transport: manifest, records, small files, large files, commit.
// What a reader gets wrong: nothing is deleted on Android unless the commit goes out, and it goes out last and only
// when every send before it succeeded; a file refused for its hash is sent once more from the start.
import Foundation

public struct PushProgress: Sendable {
    public var phase: String
    public var sentBytes: Int64
    public var totalBytes: Int64
}

public struct PushResult: Equatable, Sendable {
    public var recordsSent: Int
    public var filesSent: Int
    public var removedRecords: Int
    public var removedFiles: Int
}

public struct Pusher: Sendable {
    let transport: any PushTransport

    public init(transport: any PushTransport) { self.transport = transport }

    public func run(
        records: [String: Data], files: [String: LocalFile], progress: @Sendable (PushProgress) -> Void = { _ in }
    ) async throws -> PushResult {
        let reply = try check(await transport.get("/manifest"), "manifest")
        guard let remote = try? JSONDecoder().decode(RemoteManifest.self, from: reply.body) else { throw PushError.badAnswer }
        let plan = PushPlan.make(records: records, files: files, remote: remote)
        var sent: Int64 = 0
        let total = plan.bytes
        func report(_ phase: String) { progress(PushProgress(phase: phase, sentBytes: sent, totalBytes: total)) }
        report("records")
        for r in plan.records {
            _ = try check(await transport.put("/records/" + r.name, data: r.data), r.name)
            sent += Int64(r.data.count)
            report("records")
        }
        for planned in plan.small + plan.large {
            report(planned.file.path)
            try await send(planned)
            sent += planned.file.size - planned.offset
        }
        report("commit")
        let body = try JSONSerialization.data(
            withJSONObject: ["records": plan.commitRecords, "files": plan.commitFiles], options: [.sortedKeys, .withoutEscapingSlashes])
        let done = try check(await transport.post("/commit", json: body), "commit")
        let answer = (try? JSONSerialization.jsonObject(with: done.body)) as? [String: Any]
        return PushResult(
            recordsSent: plan.records.count, filesSent: plan.small.count + plan.large.count,
            removedRecords: (answer?["removedRecords"] as? [Any])?.count ?? 0, removedFiles: answer?["removedFiles"] as? Int ?? 0)
    }

    private func send(_ planned: PlannedFile) async throws {
        let f = planned.file
        var offset = planned.offset
        for attempt in 0..<3 {
            let reply = try await transport.put("/files/" + f.path, file: f.url, from: offset, total: f.size, sha256: f.hash)
            switch reply.status {
            case 204: return
            case 416 where attempt < 2:
                // Android holds another length than the manifest said: continue from the one it names.
                offset = reply.headers["x-partial-size"].flatMap { Int64($0) } ?? 0
            case 409 where offset > 0 && attempt < 2:
                offset = 0
            default:
                throw PushError.refused(status: reply.status, what: f.path)
            }
        }
    }

    private func check(_ reply: PushReply, _ what: String) throws -> PushReply {
        if reply.status == 401 { throw PushError.unauthorized }
        guard (200..<300).contains(reply.status) else { throw PushError.refused(status: reply.status, what: what) }
        return reply
    }
}
