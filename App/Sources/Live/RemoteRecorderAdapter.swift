// The K7's own recorder, seen from the phone: the state it reports and the four orders it takes, all through AppModel
// so a take started from the phone is exactly one started from the rec button (the panel's flag, the song, the session).
import Foundation
import RehearsalRemote

final class RemoteRecorderAdapter: RemoteRecorder, @unchecked Sendable {
    private let model: AppModel

    init(model: AppModel) { self.model = model }

    @MainActor static func state(of model: AppModel) -> RemoteState {
        var s = RemoteState()
        let rec = model.recorder
        guard model.recording else {
            s.failure = rec.failure
            return s
        }
        s.state = rec.paused ? .paused : .recording
        s.elapsed = rec.elapsed
        s.level = rec.paused ? 0 : LevelMeter.position(rec.level)
        s.songId = model.takeSongID ?? ""
        s.songTitle = model.library.songs.first { $0.id == model.takeSongID }?.title ?? ""
        s.pauseCause = rec.pauseCause.map { cause in
            switch cause {
            case .user: RestCause.user
            case .inputLost: .inputLost
            case .interrupted: .interrupted
            }
        }
        s.failure = rec.failure
        // The window the panel draws, at most as many samples as the phone can use.
        s.samples = Array(rec.liveSamples.suffix(150))
        s.windowStart = rec.liveWindowStart
        s.moments = rec.liveMoments
        return s
    }

    func state() async -> RemoteState { await MainActor.run { Self.state(of: model) } }

    func songs() async -> [RemoteSong] {
        await MainActor.run { model.library.songs.map { RemoteSong(id: $0.id, title: $0.title, artist: $0.artist) } }
    }

    func start(songID: String?) async -> StartOutcome {
        if await MainActor.run(body: { model.recording }) { return .alreadyRecording }
        return await begin(songID)
    }

    private func begin(_ songID: String?) async -> StartOutcome {
        await MainActor.run { model.notice = nil }
        let song = await MainActor.run { model.library.songs.first { $0.id == songID } }
        await model.startTake(song: song)
        return await MainActor.run {
            model.recording ? .started : .refused(model.recorder.failure ?? "The microphone did not answer. Allow it for K7 REC in Settings.")
        }
    }

    func pause() async -> Bool {
        await MainActor.run {
            guard model.recording, !model.recorder.paused else { return false }
            model.recorder.pause()
            return true
        }
    }

    func resume() async -> Bool {
        let resting = await MainActor.run { model.recording && model.recorder.paused }
        guard resting else { return false }
        await model.resumeTake()
        return await MainActor.run { model.recording && !model.recorder.paused }
    }

    func stop() async -> StopOutcome {
        guard await MainActor.run(body: { model.recording }) else { return .notRecording }
        // The id comes back from the stop itself: the Takes tab clears `stoppedTake` as soon as it has opened the take.
        return await model.stopTake().map { .saved(takeID: $0) } ?? .empty
    }

    // MARK: handing a take to a phone

    func takes() async -> [RemoteTake] {
        await MainActor.run { model.recorder.takes }.compactMap { take in
            guard let url = take.audioURL else { return nil }
            let size = ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
            return RemoteTake(id: take.id, title: take.title, songId: take.songID, createdAt: take.date.timeIntervalSince1970,
                              duration: take.duration, audioName: url.lastPathComponent, size: size)
        }
    }

    func takeRecord(id: String) async -> Data? {
        guard let sync = await MainActor.run(body: { model.sync }) else { return nil }
        return await sync.takeRecord(id: id)
    }

    func takeAudio(id: String) async -> URL? {
        guard let url = await audioURL(id), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    @MainActor private func audioURL(_ id: String) async -> URL? { await model.recorder.take(id: id)?.audioURL }
}
