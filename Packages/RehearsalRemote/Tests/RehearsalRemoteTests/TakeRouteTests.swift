// The routes that hand a take to a phone: the list, the record, and the audio file by range.
import Foundation
import Testing

@testable import RehearsalRemote

@Suite struct ByteRangeTests {
    @Test func readsTheThreeFormsAgainstTheSize() {
        #expect(ByteRange.parse("bytes=100-", size: 1000) == .partial(offset: 100, length: 900))
        #expect(ByteRange.parse("bytes=0-99", size: 1000) == .partial(offset: 0, length: 100))
        #expect(ByteRange.parse("bytes=900-5000", size: 1000) == .partial(offset: 900, length: 100), "an end past the file is held to it")
        #expect(ByteRange.parse("bytes=-50", size: 1000) == .partial(offset: 950, length: 50))
    }

    @Test func anOffsetPastTheEndIsUnsatisfiableAndWhatIsNotARangeIsTheWholeFile() {
        #expect(ByteRange.parse("bytes=1000-", size: 1000) == .unsatisfiable)
        #expect(ByteRange.parse("bytes=5-3", size: 1000) == .whole)
        #expect(ByteRange.parse(nil, size: 1000) == .whole)
        #expect(ByteRange.parse("items=1-2", size: 1000) == .whole)
        #expect(ByteRange.parse("bytes=0-1,5-6", size: 1000) == .whole, "several ranges are not served")
    }
}

@Suite struct TakeRouteTests {
    private let fingerprint = Data((0..<32).map { UInt8($0) })
    private let audio = Data((0..<5000).map { UInt8($0 % 251) })

    private func make() throws -> (RemoteService, String, URL) {
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 5 })
        let token = pairing.pair(proof: RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint), name: "Pixel")!.token
        let recorder = FakeRecorder()
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("take-\(UUID().uuidString).m4a")
        try audio.write(to: url)
        recorder.held["t1"] = (Data("{\"take\":{\"id\":\"t1\"}}".utf8), url)
        recorder.held["t2"] = (Data("{}".utf8), nil)
        return (RemoteService(pairing: pairing, recorder: recorder), token, url)
    }

    private func get(_ service: RemoteService, _ path: String, _ token: String?, range: String? = nil) async -> RemoteReply {
        var headers: [String: String] = [:]
        if let token { headers["authorization"] = "Bearer \(token)" }
        if let range { headers["range"] = range }
        return await service.handle(HTTPRequest(method: "GET", path: path, headers: headers))
    }

    @Test func theListAndTheRecordAreOffered() async throws {
        let (service, token, _) = try make()
        guard case .response(let list) = await get(service, "/remote/takes", token) else { Issue.record("no list"); return }
        #expect((try JSONDecoder().decode([RemoteTake].self, from: list.body)).map(\.id) == ["t1", "t2"])
        guard case .response(let record) = await get(service, "/remote/takes/t1", token) else { Issue.record("no record"); return }
        #expect(record.status == 200 && String(decoding: record.body, as: UTF8.self) == "{\"take\":{\"id\":\"t1\"}}")
    }

    @Test func theWholeAudioComesWithItsDigestAndSize() async throws {
        let (service, token, url) = try make()
        guard case .file(let f) = await get(service, "/remote/takes/t1/audio", token) else { Issue.record("no file"); return }
        #expect(f.status == 200 && f.url == url && f.offset == 0 && f.length == 5000)
        #expect(f.headers["X-Sha256"] == (try FileDigest.sha256(of: url)))
        #expect(f.headers["Accept-Ranges"] == "bytes" && f.headers["X-File-Size"] == "5000")
        #expect(String(decoding: f.head(keepAlive: true), as: UTF8.self).contains("Content-Length: 5000"))
    }

    @Test func aRangeGivesAPartialAnswerWithItsContentRangeAndTheWholeFilesDigest() async throws {
        let (service, token, url) = try make()
        guard case .file(let f) = await get(service, "/remote/takes/t1/audio", token, range: "bytes=4000-") else { Issue.record("no file"); return }
        #expect(f.status == 206 && f.offset == 4000 && f.length == 1000)
        #expect(f.headers["Content-Range"] == "bytes 4000-4999/5000")
        #expect(f.headers["X-Sha256"] == (try FileDigest.sha256(of: url)), "the digest is of the whole file, so a resumed copy can be checked")
        guard case .response(let late) = await get(service, "/remote/takes/t1/audio", token, range: "bytes=5000-") else { Issue.record("no refusal"); return }
        #expect(late.status == 416 && late.headers["Content-Range"] == "bytes */5000")
    }

    @Test func whatIsNotATakesOwnFileIsNotFoundAndNothingNeedsNoToken() async throws {
        let (service, token, _) = try make()
        for path in ["/remote/takes/nope", "/remote/takes/t2/audio", "/remote/takes/t1/other", "/remote/takes//audio", "/remote/takes/t1/audio/x", "/remote/takes/..%2F..%2Fetc"] {
            guard case .response(let r) = await get(service, path, token) else { Issue.record("\(path) gave a file"); continue }
            #expect(r.status == 404, "\(path)")
        }
        for path in ["/remote/takes", "/remote/takes/t1", "/remote/takes/t1/audio"] {
            guard case .response(let r) = await get(service, path, nil) else { Issue.record("\(path) gave a file"); continue }
            #expect(r.status == 401, "\(path)")
        }
    }
}
