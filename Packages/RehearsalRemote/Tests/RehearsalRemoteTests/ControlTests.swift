// Pairing and the routes: who may drive the K7, and what each order does to a recorder.
import Foundation
import Testing

@testable import RehearsalRemote

@Suite struct PairingTests {
    private let fingerprint = Data((0..<32).map { UInt8($0) })

    @Test func theProofMatchesTheVectorOfDocsPushAndTheAndroidTests() {
        #expect(RemotePairing.proof(code: "123456", fingerprint: fingerprint) == "c20c6fe6afbb0d44764b3f820d38ccc80aa76058e6651c73698c7cc4c167b57a")
    }

    @Test func aGoodProofEarnsAUsableTokenOnceAndOnlyItsHashIsKept() {
        let vault = MemoryVault()
        let p = RemotePairing(fingerprint: fingerprint, vault: vault, digits: { 42 })
        let code = p.newCode()
        #expect(code == "000042")
        let paired = p.pair(proof: RemotePairing.proof(code: code, fingerprint: fingerprint), name: "Pixel")
        #expect(paired != nil && p.authorize(paired?.token)?.name == "Pixel")
        #expect(vault.controllers().count == 1 && !vault.controllers()[0].tokenHash.contains(paired!.token))
        #expect(p.pair(proof: RemotePairing.proof(code: code, fingerprint: fingerprint), name: "Again") == nil, "a code works once")
        #expect(p.authorize("0000") == nil && p.authorize(nil) == nil)
    }

    @Test func aProofOverAnotherFingerprintFailsAndFiveWrongOnesLockTheCode() {
        let p = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 7 })
        let code = p.newCode()
        #expect(p.pair(proof: RemotePairing.proof(code: code, fingerprint: Data(repeating: 9, count: 32)), name: "x") == nil)
        for _ in 1..<RemotePairing.maxFailures { _ = p.pair(proof: "00", name: "x") }
        #expect(p.code == nil)
        #expect(p.pair(proof: RemotePairing.proof(code: code, fingerprint: fingerprint), name: "x") == nil)
    }

    @Test func aRevokedControllerLosesItsToken() {
        let p = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 1 })
        let paired = p.pair(proof: RemotePairing.proof(code: p.newCode(), fingerprint: fingerprint), name: "Pixel")!
        p.revoke(id: paired.controller.id)
        #expect(p.authorize(paired.token) == nil)
    }
}

/// A recorder that does what the K7's does, in memory.
final class FakeRecorder: RemoteRecorder, @unchecked Sendable {
    private let lock = NSLock()
    private var s = RemoteState()
    var micRefused: String?
    var calls: [String] = []
    /// What the K7 holds: a take's id with its record and its audio file.
    var held: [String: (record: Data, audio: URL?)] = [:]

    func state() async -> RemoteState { lock.withLock { s } }
    func songs() async -> [RemoteSong] { [RemoteSong(id: "s1", title: "Sinnerman", artist: "Nina Simone")] }
    func takes() async -> [RemoteTake] {
        held.keys.sorted().map { RemoteTake(id: $0, title: "Take \($0)", songId: "s1", createdAt: 1_700_000_000, duration: 12, audioName: "\($0).m4a", size: 0) }
    }
    func takeRecord(id: String) async -> Data? { held[id]?.record }
    func takeAudio(id: String) async -> URL? { held[id]?.audio }
    func start(songID: String?) async -> StartOutcome {
        lock.withLock {
            calls.append("start \(songID ?? "-")")
            if s.state != .idle { return .alreadyRecording }
            if let why = micRefused { return .refused(why) }
            s.state = .recording
            s.songId = songID ?? ""
            return .started
        }
    }
    func pause() async -> Bool { lock.withLock { guard s.state == .recording else { return false }; s.state = .paused; s.pauseCause = .user; return true } }
    func resume() async -> Bool { lock.withLock { guard s.state == .paused else { return false }; s.state = .recording; s.pauseCause = nil; return true } }
    func stop() async -> StopOutcome {
        lock.withLock {
            guard s.state != .idle else { return .notRecording }
            s = RemoteState()
            return .saved(takeID: "take-1")
        }
    }
}

@Suite struct ServiceTests {
    private let fingerprint = Data((0..<32).map { UInt8($0) })

    private func make() -> (RemoteService, FakeRecorder, String, [String]) {
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 5 })
        let paired = pairing.pair(proof: RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint), name: "Pixel")!
        let recorder = FakeRecorder()
        return (RemoteService(pairing: pairing, recorder: recorder), recorder, paired.token, [])
    }

    private func call(_ service: RemoteService, _ method: String, _ path: String, token: String?, body: String = "") async -> (Int, [String: Any]) {
        var headers: [String: String] = [:]
        if let token { headers["authorization"] = "Bearer \(token)" }
        guard case .response(let r) = await service.handle(HTTPRequest(method: method, path: path, headers: headers, body: Data(body.utf8))) else { return (-1, [:]) }
        return (r.status, (try? JSONSerialization.jsonObject(with: r.body)) as? [String: Any] ?? [:])
    }

    @Test func everyRouteButPairNeedsAToken() async {
        let (service, _, token, _) = make()
        for path in ["/remote/state", "/remote/songs", "/remote/events"] { #expect(await call(service, "GET", path, token: nil).0 == 401) }
        #expect(await call(service, "POST", "/remote/record", token: "wrong").0 == 401)
        #expect(await call(service, "GET", "/remote/state", token: token).0 == 200)
    }

    @Test func pairingOverTheRouteReturnsATokenThatThenWorks() async {
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 9 })
        let service = RemoteService(pairing: pairing, recorder: FakeRecorder())
        let proof = RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint)
        let (status, body) = await call(service, "POST", "/pair", token: nil, body: "{\"proof\":\"\(proof)\",\"name\":\"Pixel 8\"}")
        #expect(status == 200)
        let token = body["token"] as? String
        #expect(token?.count == 64)
        #expect(await call(service, "GET", "/remote/state", token: token).0 == 200)
        #expect(await call(service, "POST", "/pair", token: nil, body: "{\"proof\":\"\(proof)\"}").0 == 401)
    }

    @Test func aTakeIsStartedPausedResumedAndStoppedAndTheStateFollows() async {
        let (service, recorder, token, _) = make()
        let started = await call(service, "POST", "/remote/record", token: token, body: "{\"songId\":\"s1\"}")
        #expect(started.0 == 200 && started.1["state"] as? String == "recording" && started.1["controller"] as? String == "Pixel")
        #expect(recorder.calls == ["start s1"])
        #expect((await call(service, "POST", "/remote/pause", token: token)).1["state"] as? String == "paused")
        #expect((await call(service, "POST", "/remote/pause", token: token)).0 == 409)
        #expect((await call(service, "POST", "/remote/resume", token: token)).1["state"] as? String == "recording")
        let stopped = await call(service, "POST", "/remote/stop", token: token)
        #expect(stopped.0 == 200 && stopped.1["takeId"] as? String == "take-1" && stopped.1["state"] as? String == "idle")
        #expect((await call(service, "GET", "/remote/state", token: token)).1["controller"] == nil)
    }

    @Test func aSecondStartIsAConflictAndAStopWithNoTakeToo() async {
        let (service, _, token, _) = make()
        #expect((await call(service, "POST", "/remote/stop", token: token)).0 == 409)
        _ = await call(service, "POST", "/remote/record", token: token)
        let again = await call(service, "POST", "/remote/record", token: token)
        #expect(again.0 == 409 && again.1["error"] as? String == "already_recording")
    }

    @Test func aMicrophoneTheK7RefusesIsTold() async {
        let (service, recorder, token, _) = make()
        recorder.micRefused = "Allow the microphone for K7 REC in Settings."
        let r = await call(service, "POST", "/remote/record", token: token)
        #expect(r.0 == 422 && r.1["message"] as? String == "Allow the microphone for K7 REC in Settings.")
    }

    @Test func everyOrderIsAnnouncedWithTheNameOfThePhone() async {
        let pairing = RemotePairing(fingerprint: fingerprint, vault: MemoryVault(), digits: { 5 })
        let token = pairing.pair(proof: RemotePairing.proof(code: pairing.newCode(), fingerprint: fingerprint), name: "Pixel")!.token
        let log = LockedLog()
        let service = RemoteService(pairing: pairing, recorder: FakeRecorder(), announce: { command, who in log.add("\(command.rawValue) by \(who)") })
        _ = await call(service, "POST", "/remote/record", token: token)
        _ = await call(service, "POST", "/remote/stop", token: token)
        #expect(log.items == ["start by Pixel", "stop by Pixel"])
    }

    @Test func songsAreListedAndAnUnknownRouteIsNotFound() async {
        let (service, _, token, _) = make()
        let songs = await service.handle(HTTPRequest(method: "GET", path: "/remote/songs", headers: ["authorization": "Bearer \(token)"]))
        guard case .response(let r) = songs else { Issue.record("not a response"); return }
        #expect((try? JSONDecoder().decode([RemoteSong].self, from: r.body))?.first?.title == "Sinnerman")
        #expect((await call(service, "GET", "/remote/nothing", token: token)).0 == 404)
    }

    @Test func theEventRouteHandsTheConnectionToTheTransportWithTheControllersName() async {
        let (service, _, token, _) = make()
        let reply = await service.handle(HTTPRequest(method: "GET", path: "/remote/events", headers: ["authorization": "Bearer \(token)"]))
        #expect(reply == .stream(controller: "Pixel"))
    }
}

final class LockedLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    func add(_ s: String) { lock.withLock { list.append(s) } }
    var items: [String] { lock.withLock { list } }
}
