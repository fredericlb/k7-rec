// The push's own logic: the proof, the plan, the order of a run and its retries, the scan and the path encoding.
import Foundation
import Testing

@testable import RehearsalPush

@Suite struct ProofTests {
    @Test func matchesTheVectorOfDocsPush() {
        let fingerprint = Data((0..<32).map { UInt8($0) })
        #expect(PushProof.proof(code: "123456", fingerprint: fingerprint) == "c20c6fe6afbb0d44764b3f820d38ccc80aa76058e6651c73698c7cc4c167b57a")
    }

    @Test func hashesDataAndFilesTheSame() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("h-\(UUID().uuidString)")
        try Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(try PushProof.sha256(of: url) == PushProof.sha256(Data("abc".utf8)))
        #expect(PushProof.sha256(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }
}

private func file(_ path: String, _ size: Int64, _ hash: String = "h") -> LocalFile {
    LocalFile(path: path, url: URL(fileURLWithPath: "/dev/null/\(path)"), size: size, hash: hash)
}

@Suite struct PlanTests {
    @Test func sendsOnlyWhatDiffersRecordsFirstSmallBeforeLarge() {
        let records = ["song-a.json": Data("A".utf8), "song-b.json": Data("B".utf8), "take-t.json": Data("T".utf8)]
        let files = [
            "Songs/a/lyrics.txt": file("Songs/a/lyrics.txt", 100), "Songs/a/original.flac": file("Songs/a/original.flac", 50_000_000),
            "Songs/a/same.txt": file("Songs/a/same.txt", 5, "x"), "Takes/t.m4a": file("Takes/t.m4a", 5_000_000),
        ]
        let remote = RemoteManifest(
            records: ["song-a.json": PushProof.sha256(Data("A".utf8)), "song-gone.json": "zz"],
            files: ["Songs/a/same.txt": .init(size: 5, hash: "x")])
        let plan = PushPlan.make(records: records, files: files, remote: remote)
        #expect(plan.records.map(\.name) == ["song-b.json", "take-t.json"])
        #expect(plan.small.map(\.file.path) == ["Songs/a/lyrics.txt"])
        #expect(plan.large.map(\.file.path) == ["Songs/a/original.flac", "Takes/t.m4a"])
        #expect(plan.commitRecords == ["song-a.json", "song-b.json", "take-t.json"])
        #expect(plan.commitFiles.count == 4)
    }

    @Test func aFileWithTheSameHashButAnotherSizeIsSentAgain() {
        let plan = PushPlan.make(records: [:], files: ["Songs/a/x": file("Songs/a/x", 10, "h")], remote: RemoteManifest(files: ["Songs/a/x": .init(size: 9, hash: "h")]))
        #expect(plan.small.count == 1)
    }

    @Test func aPartialTransferContinuesWhereItStoppedUnlessItIsOutOfRange() {
        let files = ["Takes/t.m4a": file("Takes/t.m4a", 5_000_000), "Takes/u.m4a": file("Takes/u.m4a", 5_000_000)]
        let plan = PushPlan.make(records: [:], files: files, remote: RemoteManifest(partial: ["Takes/t.m4a": 1_000_000, "Takes/u.m4a": 9_000_000]))
        #expect(plan.large.map(\.offset) == [1_000_000, 0])
        #expect(plan.bytes == 4_000_000 + 5_000_000)
    }

    @Test func nothingToSendIsEmptyButStillCommits() {
        let plan = PushPlan.make(records: ["song-a.json": Data("A".utf8)], files: [:], remote: RemoteManifest(records: ["song-a.json": PushProof.sha256(Data("A".utf8))]))
        #expect(plan.isEmpty && plan.commitRecords == ["song-a.json"])
    }

    @Test func aManifestMissingFieldsReadsAsEmpty() throws {
        let m = try JSONDecoder().decode(RemoteManifest.self, from: Data("{}".utf8))
        #expect(m == RemoteManifest())
    }
}

/// A fake Android: the same answers the real service gives, enough to check the order and the retries.
final class FakePhone: PushTransport, @unchecked Sendable {
    private let lock = NSLock()
    var log: [String] = []
    var manifest = "{\"records\":{},\"files\":{},\"partial\":{}}"
    var fileAnswers: [Int] = []
    var partialSize = "0"
    var offsets: [Int64] = []

    private func note(_ s: String) { lock.withLock { log.append(s) } }

    func get(_ path: String) async throws -> PushReply { note("GET \(path)"); return PushReply(status: 200, body: Data(manifest.utf8)) }
    func post(_ path: String, json: Data) async throws -> PushReply {
        note("POST \(path) \(String(decoding: json, as: UTF8.self))")
        return PushReply(status: 200, body: Data("{\"removedRecords\":[\"song-old.json\"],\"removedFiles\":2}".utf8))
    }
    func put(_ path: String, data: Data) async throws -> PushReply { note("PUT \(path)"); return PushReply(status: 204) }
    func put(_ path: String, file: URL, from offset: Int64, total: Int64, sha256: String) async throws -> PushReply {
        note("PUT \(path) from \(offset)")
        let status = lock.withLock { () -> Int in offsets.append(offset); return fileAnswers.isEmpty ? 204 : fileAnswers.removeFirst() }
        return PushReply(status: status, headers: status == 416 ? ["x-partial-size": partialSize] : [:])
    }
}

@Suite struct PusherTests {
    @Test func runsManifestRecordsSmallLargeThenCommitAndReportsTheAnswer() async throws {
        let phone = FakePhone()
        let result = try await Pusher(transport: phone).run(
            records: ["song-a.json": Data("A".utf8)],
            files: ["Songs/a/big.flac": file("Songs/a/big.flac", 9_000_000), "Songs/a/lyrics.txt": file("Songs/a/lyrics.txt", 10)])
        #expect(phone.log == [
            "GET /manifest", "PUT /records/song-a.json", "PUT /files/Songs/a/lyrics.txt from 0", "PUT /files/Songs/a/big.flac from 0",
            "POST /commit {\"files\":[\"Songs/a/big.flac\",\"Songs/a/lyrics.txt\"],\"records\":[\"song-a.json\"]}",
        ])
        #expect(result == PushResult(recordsSent: 1, filesSent: 2, removedRecords: 1, removedFiles: 2))
    }

    @Test func aCutOffFileIsContinuedFromTheLengthAndroidNames() async throws {
        let phone = FakePhone()
        phone.fileAnswers = [416, 204]
        phone.partialSize = "4000"
        _ = try await Pusher(transport: phone).run(records: [:], files: ["Takes/t.m4a": file("Takes/t.m4a", 9_000_000)])
        #expect(phone.offsets == [0, 4000])
    }

    @Test func aHashRefusalOnAResumeRestartsFromZero() async throws {
        let phone = FakePhone()
        phone.manifest = "{\"partial\":{\"Takes/t.m4a\":4000}}"
        phone.fileAnswers = [409, 204]
        _ = try await Pusher(transport: phone).run(records: [:], files: ["Takes/t.m4a": file("Takes/t.m4a", 9_000_000)])
        #expect(phone.offsets == [4000, 0])
    }

    @Test func aRefusedFileStopsTheRunBeforeTheCommit() async throws {
        let phone = FakePhone()
        phone.fileAnswers = [400]
        await #expect(throws: PushError.refused(status: 400, what: "Songs/a/x")) {
            _ = try await Pusher(transport: phone).run(records: [:], files: ["Songs/a/x": file("Songs/a/x", 3)])
        }
        #expect(!phone.log.contains { $0.hasPrefix("POST") })
    }

    @Test func aTokenThatIsRefusedIsReportedAsUnauthorized() async throws {
        final class Locked: PushTransport, @unchecked Sendable {
            func get(_ path: String) async throws -> PushReply { PushReply(status: 401) }
            func post(_ path: String, json: Data) async throws -> PushReply { PushReply(status: 401) }
            func put(_ path: String, data: Data) async throws -> PushReply { PushReply(status: 401) }
            func put(_ path: String, file: URL, from offset: Int64, total: Int64, sha256: String) async throws -> PushReply { PushReply(status: 401) }
        }
        await #expect(throws: PushError.unauthorized) { _ = try await Pusher(transport: Locked()).run(records: [:], files: [:]) }
    }
}

@Suite struct ScanTests {
    @Test func listsSongsAndTakesOnlyAndHashesEachChangeOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("lib-\(UUID().uuidString)")
        let fm = FileManager.default
        for dir in ["Songs/a b", "Takes", "Records", "Models"] { try fm.createDirectory(at: root.appendingPathComponent(dir), withIntermediateDirectories: true) }
        defer { try? fm.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("Songs/a b/lyrics.txt"))
        try Data("y".utf8).write(to: root.appendingPathComponent("Takes/t.m4a"))
        try Data("z".utf8).write(to: root.appendingPathComponent("Songs/a b/.hidden"))
        try Data("r".utf8).write(to: root.appendingPathComponent("Records/song-a.json"))
        try Data("m".utf8).write(to: root.appendingPathComponent("Models/m.bin"))
        let cache = MemoryHashCache()
        let scan = try LibraryScan.scan(root: root, cache: cache)
        #expect(scan.files.keys.sorted() == ["Songs/a b/lyrics.txt", "Takes/t.m4a"])
        #expect(scan.files["Takes/t.m4a"]?.hash == PushProof.sha256(Data("y".utf8)))
        #expect(scan.files["Takes/t.m4a"]?.size == 1)
        #expect(cache.hash(path: "Takes/t.m4a", size: 1, modified: scan.files["Takes/t.m4a"].map { (try? $0.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate?.timeIntervalSince1970) ?? 0 } ?? 0) != nil)
    }
}

@Suite struct NormalizationTests {
    @Test func aDecomposedFolderNameIsSentAsItsPrecomposedSpelling() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("nfd-\(UUID().uuidString)")
        let decomposed = "Ou\u{300} sont"
        try fm.createDirectory(at: root.appendingPathComponent("Songs/\(decomposed)"), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        try Data("x".utf8).write(to: root.appendingPathComponent("Songs/\(decomposed)/a.txt"))
        let scan = try LibraryScan.scan(root: root, cache: MemoryHashCache())
        #expect(scan.files.keys.map { Array($0.unicodeScalars).count } == [Array("Songs/O\u{F9} sont/a.txt".unicodeScalars).count])
        #expect(scan.files.keys.first == "Songs/O\u{F9} sont/a.txt")
    }
}

@Suite struct PairedDeviceTests {
    @Test func aDeviceSavedBeforeTheServiceNameWasKeptStillReads() throws {
        let old = Data(#"{"host":"10.0.0.2","port":4000,"fingerprint":"AAAA","token":"t","name":"Pixel"}"#.utf8)
        let device = try JSONDecoder().decode(PairedDevice.self, from: old)
        #expect(device.service == nil && device.port == 4000)
        let again = try JSONDecoder().decode(PairedDevice.self, from: JSONEncoder().encode(PairedDevice(host: "h", port: 1, fingerprint: Data([1]), token: "t", name: "n", service: "Pixel 7")))
        #expect(again.service == "Pixel 7")
    }
}

@Suite struct PathTests {
    @Test func everyPartIsEncodedAndSlashesStay() {
        #expect(URLSessionTransport.encoded("/files/Songs/Où sont+ils/a b.txt") == "/files/Songs/O%C3%B9%20sont%2Bils/a%20b.txt")
    }

    @Test func copyTailKeepsOnlyTheEndOfAFile() throws {
        let fm = FileManager.default
        let a = fm.temporaryDirectory.appendingPathComponent("a-\(UUID().uuidString)")
        let b = fm.temporaryDirectory.appendingPathComponent("b-\(UUID().uuidString)")
        try Data("0123456789".utf8).write(to: a)
        defer { try? fm.removeItem(at: a); try? fm.removeItem(at: b) }
        try URLSessionTransport.copyTail(of: a, from: 4, to: b)
        #expect(try String(contentsOf: b, encoding: .utf8) == "456789")
    }
}
