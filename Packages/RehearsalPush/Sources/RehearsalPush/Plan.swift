// Plan.swift: what to send, from what the phone holds and what Android says it has; pure, so it tests without a socket.
// What a reader gets wrong: the order IS the plan: records, small files, large files, then the commit (docs/push.md).
import Foundation

public struct RemoteManifest: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var size: Int64
        public var hash: String
    }
    public var records: [String: String]
    public var files: [String: Entry]
    public var partial: [String: Int64]

    public init(records: [String: String] = [:], files: [String: Entry] = [:], partial: [String: Int64] = [:]) {
        (self.records, self.files, self.partial) = (records, files, partial)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        records = try c.decodeIfPresent([String: String].self, forKey: .records) ?? [:]
        files = try c.decodeIfPresent([String: Entry].self, forKey: .files) ?? [:]
        partial = try c.decodeIfPresent([String: Int64].self, forKey: .partial) ?? [:]
    }
}

public struct PlannedFile: Equatable, Sendable {
    public var file: LocalFile
    /// Where to continue a transfer Android kept; 0 sends the whole file.
    public var offset: Int64
}

public struct PushPlan: Equatable, Sendable {
    public var records: [(name: String, data: Data)]
    public var small: [PlannedFile]
    public var large: [PlannedFile]
    public var commitRecords: [String]
    public var commitFiles: [String]

    public static func == (a: PushPlan, b: PushPlan) -> Bool {
        a.records.map(\.name) == b.records.map(\.name) && a.small == b.small && a.large == b.large
            && a.commitRecords == b.commitRecords && a.commitFiles == b.commitFiles
    }

    public static let smallLimit: Int64 = 1 << 20

    public var bytes: Int64 {
        records.reduce(0) { $0 + Int64($1.data.count) } + (small + large).reduce(0) { $0 + $1.file.size - $1.offset }
    }

    public var isEmpty: Bool { records.isEmpty && small.isEmpty && large.isEmpty }

    public static func make(records: [String: Data], files: [String: LocalFile], remote: RemoteManifest) -> PushPlan {
        let sendRecords = records.keys.sorted().filter { remote.records[$0] != PushProof.sha256(records[$0]!) }
            .map { (name: $0, data: records[$0]!) }
        var small: [PlannedFile] = []
        var large: [PlannedFile] = []
        for path in files.keys.sorted() {
            let f = files[path]!
            if let have = remote.files[path], have.hash == f.hash, have.size == f.size { continue }
            let offset = remote.partial[path].flatMap { $0 > 0 && $0 < f.size ? $0 : nil } ?? 0
            let planned = PlannedFile(file: f, offset: offset)
            if f.size <= smallLimit { small.append(planned) } else { large.append(planned) }
        }
        return PushPlan(records: sendRecords, small: small, large: large, commitRecords: records.keys.sorted(), commitFiles: files.keys.sorted())
    }
}
