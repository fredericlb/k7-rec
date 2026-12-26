import Foundation
import Network
import RehearsalPush
import RehearsalRemote
import Testing
@testable import RehearsalReceive

/// The iPhone's own pusher over plain HTTP on loopback.
private struct Loopback: PushTransport {
    let port: Int
    let token: String

    private func call(_ method: String, _ path: String, _ body: Data? = nil, _ headers: [String: String] = [:]) async throws -> PushReply {
        let escaped = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)!
        var r = URLRequest(url: URL(string: "http://127.0.0.1:\(port)\(escaped)")!)
        r.httpMethod = method
        r.httpBody = body
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await URLSession.shared.data(for: r)
        return PushReply(status: (response as! HTTPURLResponse).statusCode, body: data)
    }

    func get(_ path: String) async throws -> PushReply { try await call("GET", path) }
    func post(_ path: String, json: Data) async throws -> PushReply { try await call("POST", path, json) }
    func put(_ path: String, data: Data) async throws -> PushReply { try await call("PUT", path, data) }
    func put(_ path: String, file: URL, from offset: Int64, total: Int64, sha256: String) async throws -> PushReply {
        var headers = ["X-Sha256": sha256]
        if offset > 0 { headers["Content-Range"] = "bytes \(offset)-\(total - 1)/\(total)" }
        return try await call("PUT", path, try Data(contentsOf: file).dropFirst(Int(offset)), headers)
    }
}

@Suite struct ReceiveTests {
    private func temp() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("receive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private let record = Data(#"{"song":{"id":"a","title":"Été","folder":"Été a"},"files":[{"id":"1","songId":"a","kind":"lyrics","path":"Été a/lyrics.txt"},{"id":"2","songId":"a","kind":"audio","path":"Été a/original.mp3"}]}"#.utf8)

    private func files(in dir: URL) throws -> [String: LocalFile] {
        let song = dir.appendingPathComponent("Songs/Été a")
        try FileManager.default.createDirectory(at: song, withIntermediateDirectories: true)
        try Data("la la".utf8).write(to: song.appendingPathComponent("lyrics.txt"))
        try Data(repeating: 7, count: 3 << 20).write(to: song.appendingPathComponent("original.mp3"))
        return try LibraryScan.scan(root: dir.resolvingSymlinksInPath(), cache: MemoryHashCache()).files
    }

    @Test func aPushFillsTheLibraryAndAnEmptierOneDropsWhatLeft() async throws {
        let library = ReceiveLibrary(root: try temp())
        let fingerprint = Data((0..<32).map { $0 })
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault())
        let made = try #require(pairing.pair(proof: RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint), name: "i"))
        let server = try ReceiveServer(service: ReceiveService(library: library, pairing: pairing), parameters: .tcp)
        let port = try await server.start()
        defer { server.stop() }
        let pusher = Pusher(transport: Loopback(port: port, token: made.token))
        let all = try files(in: try temp())

        let first = try await pusher.run(records: ["song-a.json": record], files: all)
        #expect(first.recordsSent == 1 && first.filesSent == 2)
        let song = try #require(library.songs().first)
        #expect(song.song.title == "Été" && song.lyrics == "la la" && song.audio != nil)
        let again = try await pusher.run(records: ["song-a.json": record], files: all)
        #expect(again.recordsSent == 0 && again.filesSent == 0)

        let emptied = try await pusher.run(records: [:], files: [:])
        #expect(emptied.removedRecords == 1 && emptied.removedFiles == 2 && library.songs().isEmpty)
    }

    @Test func aStrangerAWrongHashAndAnEscapingPathAreRefused() throws {
        let library = ReceiveLibrary(root: try temp())
        let fingerprint = Data((0..<32).map { $0 })
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault())
        let service = ReceiveService(library: library, pairing: pairing)
        #expect(service.begin(method: "GET", path: "/manifest", headers: [:]).end().status == 401)
        let token = try #require(pairing.pair(proof: RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint), name: "i")).token
        var headers = ["authorization": "Bearer \(token)", "x-sha256": String(repeating: "0", count: 64)]
        let wrong = service.begin(method: "PUT", path: "/files/Songs/x/a.txt", headers: headers)
        wrong.write(Data("x".utf8))
        #expect(wrong.end().status == 409)
        #expect(service.begin(method: "PUT", path: "/files/Songs/../../a", headers: headers).end().status == 400)
        headers["content-range"] = "bytes 5-9/10"
        #expect(service.begin(method: "PUT", path: "/files/Songs/x/a.txt", headers: headers).end().status == 416)
    }
}
