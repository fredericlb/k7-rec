// Service.swift: the routes of a K7 that a phone drives, over a recorder protocol the app fills.
// What a reader gets wrong: every route but /pair needs a token, and no route starts a take from nothing: the K7
// itself must be open and holding the microphone permission, and it tells the person who started it.
import Foundation

public enum StopOutcome: Equatable, Sendable {
    case saved(takeID: String)
    /// A take ended with nothing worth keeping.
    case empty
    case notRecording
}

public enum StartOutcome: Equatable, Sendable {
    case started
    case alreadyRecording
    /// The microphone is refused or the input failed to open, with the words to show.
    case refused(String)
}

/// What the app gives the service: the K7's own recorder, seen from outside.
public protocol RemoteRecorder: AnyObject, Sendable {
    func state() async -> RemoteState
    func songs() async -> [RemoteSong]
    func start(songID: String?) async -> StartOutcome
    /// False when no take runs.
    func pause() async -> Bool
    func resume() async -> Bool
    func stop() async -> StopOutcome
    /// The takes this K7 holds, newest first.
    func takes() async -> [RemoteTake]
    /// A take's record as the library's records write it (`take-<id>.json`), nil for an id it does not know.
    func takeRecord(id: String) async -> Data?
    /// A take's own audio file, nil for an id it does not know or a take with no file.
    func takeAudio(id: String) async -> URL?
}

public enum RemoteCommand: String, Sendable { case start, pause, resume, stop }

public enum RemoteReply: Sendable, Equatable {
    case response(HTTPResponse)
    /// The transport sends `SSE.head`, then a feed's events, for this controller.
    case stream(controller: String)
    /// The transport sends the file's head, then its bytes.
    case file(RemoteFile)
}

public actor RemoteService {
    private let pairing: RemotePairing
    private let recorder: RemoteRecorder
    private let announce: @Sendable (RemoteCommand, String) -> Void
    private var starter: String?
    private var digests: [String: String] = [:]

    /// `announce` is told of every order and the phone's name before it runs, so the K7 can show who is recording.
    public init(pairing: RemotePairing, recorder: RemoteRecorder, announce: @escaping @Sendable (RemoteCommand, String) -> Void = { _, _ in }) {
        (self.pairing, self.recorder, self.announce) = (pairing, recorder, announce)
    }

    /// The state as a phone sees it: the recorder's, with the name of whoever started the running take.
    public func currentState() async -> RemoteState {
        var s = await recorder.state()
        if s.state == .idle { starter = nil }
        s.controller = starter
        return s
    }

    private struct PairBody: Decodable { var proof: String; var name: String? }
    private struct RecordBody: Decodable { var songId: String? }

    public func handle(_ request: HTTPRequest) async -> RemoteReply {
        if request.method == "POST", request.path == "/pair" { return .response(pair(request)) }
        guard let who = pairing.authorize(request.bearer) else { return .response(.error(401, "unauthorized", "Pair this phone first.")) }
        switch (request.method, request.path) {
        case ("GET", "/remote/state"): return .response(.json(await currentState()))
        case ("GET", "/remote/songs"): return .response(.json(await recorder.songs()))
        case ("GET", "/remote/events"): return .stream(controller: who.name)
        case ("POST", "/remote/record"):
            announce(.start, who.name)
            let songID = (try? JSONDecoder().decode(RecordBody.self, from: request.body))?.songId
            switch await recorder.start(songID: songID) {
            case .started:
                starter = who.name
                return .response(.json(await currentState()))
            case .alreadyRecording: return .response(.error(409, "already_recording", "A take is already running."))
            case .refused(let why): return .response(.error(422, "start_failed", why))
            }
        case ("POST", "/remote/pause"):
            announce(.pause, who.name)
            return await recorder.pause() ? .response(.json(await currentState())) : .response(.error(409, "not_recording", "No take is running."))
        case ("POST", "/remote/resume"):
            announce(.resume, who.name)
            return await recorder.resume() ? .response(.json(await currentState())) : .response(.error(409, "not_recording", "No take is resting."))
        case ("POST", "/remote/stop"):
            announce(.stop, who.name)
            switch await recorder.stop() {
            case .saved(let id):
                var s = await currentState()
                s.takeId = id
                return .response(.json(s))
            case .empty: return .response(.json(await currentState()))
            case .notRecording: return .response(.error(409, "not_recording", "No take is running."))
            }
        case ("GET", "/remote/takes"): return .response(.json(await recorder.takes()))
        default:
            if request.method == "GET", request.path.hasPrefix("/remote/takes/") { return await takeRoute(request) }
            return .response(.error(404, "not_found", "No such route."))
        }
    }

    /// `/remote/takes/<id>` is a record, `/remote/takes/<id>/audio` the file; an id with a slash in it names nothing.
    private func takeRoute(_ request: HTTPRequest) async -> RemoteReply {
        let parts = request.path.dropFirst("/remote/takes/".count).split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard let id = parts.first, !id.isEmpty, parts.count <= 2 else { return .response(.error(404, "not_found", "No such take.")) }
        if parts.count == 1 {
            guard let record = await recorder.takeRecord(id: id) else { return .response(.error(404, "not_found", "No such take.")) }
            return .response(HTTPResponse(status: 200, headers: ["Content-Type": "application/json"], body: record))
        }
        guard parts[1] == "audio", let url = await recorder.takeAudio(id: id), let file = audioFile(url, range: request.headers["range"])
        else { return .response(.error(404, "not_found", "No such file.")) }
        return file
    }

    private func audioFile(_ url: URL, range: String?) -> RemoteReply? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path), let size = (attributes[.size] as? NSNumber)?.int64Value else { return nil }
        let key = "\(url.path)|\(size)|\((attributes[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
        guard let digest = digests[key] ?? (try? FileDigest.sha256(of: url)) else { return nil }
        digests[key] = digest
        var headers = ["Accept-Ranges": "bytes", "Content-Type": "audio/mp4", "X-Sha256": digest, "X-File-Size": String(size)]
        switch ByteRange.parse(range, size: size) {
        case .whole: return .file(RemoteFile(status: 200, headers: headers, url: url, offset: 0, length: size))
        case .partial(let offset, let length):
            headers["Content-Range"] = "bytes \(offset)-\(offset + length - 1)/\(size)"
            return .file(RemoteFile(status: 206, headers: headers, url: url, offset: offset, length: length))
        case .unsatisfiable:
            headers["Content-Range"] = "bytes */\(size)"
            return .response(HTTPResponse(status: 416, headers: headers))
        }
    }

    private nonisolated func pair(_ request: HTTPRequest) -> HTTPResponse {
        guard let body = try? JSONDecoder().decode(PairBody.self, from: request.body),
              let paired = pairing.pair(proof: body.proof, name: body.name ?? "")
        else { return .error(401, "unauthorized", "The code was wrong, or it was used already.") }
        return .json(["token": paired.token])
    }
}
