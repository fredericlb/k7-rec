// What a phone sees of the K7's recorder, and what its orders do: the same take the rec button would make.
import RehearsalRemote
import XCTest
@testable import K7Rec

@MainActor
final class RemoteAdapterTests: XCTestCase {
    private func make() -> (AppModel, RemoteRecorderAdapter) {
        let model = AppModel()
        return (model, RemoteRecorderAdapter(model: model))
    }

    func testAnIdleK7ReportsIdle() async {
        let (_, adapter) = make()
        let s = await adapter.state()
        XCTAssertEqual(s.state, .idle)
        XCTAssertEqual(s.elapsed, 0)
        XCTAssertTrue(s.samples.isEmpty)
    }

    func testTheSongsAreTheLibrarys() async {
        let (model, adapter) = make()
        let songs = await adapter.songs()
        XCTAssertEqual(songs.map(\.id), model.library.songs.map(\.id))
        XCTAssertEqual(songs.first?.title, model.library.songs.first?.title)
    }

    func testAStartPauseResumeStopFollowsTheRecorder() async {
        let (model, adapter) = make()
        let song = model.library.songs[0]
        let started = await adapter.start(songID: song.id)
        XCTAssertEqual(started, .started)
        XCTAssertTrue(model.recording)
        var s = await adapter.state()
        XCTAssertEqual(s.state, .recording)
        XCTAssertEqual(s.songId, song.id)
        XCTAssertEqual(s.songTitle, song.title)

        let paused = await adapter.pause()
        XCTAssertTrue(paused)
        s = await adapter.state()
        XCTAssertEqual(s.state, .paused)
        XCTAssertEqual(s.pauseCause, .user)
        XCTAssertEqual(s.level, 0, "a resting take shows no level")

        let resumed = await adapter.resume()
        XCTAssertTrue(resumed)
        s = await adapter.state()
        XCTAssertEqual(s.state, .recording)

        let stopped = await adapter.stop()
        guard case .saved(let id) = stopped else { return XCTFail("the take was not saved") }
        XCTAssertFalse(id.isEmpty)
        XCTAssertFalse(model.recording)
        let after = await adapter.state()
        XCTAssertEqual(after.state, .idle)
    }

    func testOrdersThatDoNotFitTheStateAreRefused() async {
        let (_, adapter) = make()
        let noStop = await adapter.stop()
        XCTAssertEqual(noStop, .notRecording)
        let noPause = await adapter.pause()
        XCTAssertFalse(noPause)
        let noResume = await adapter.resume()
        XCTAssertFalse(noResume)
        let first = await adapter.start(songID: nil)
        XCTAssertEqual(first, .started)
        let second = await adapter.start(songID: nil)
        XCTAssertEqual(second, .alreadyRecording)
        let pausedTwice = await adapter.pause()
        XCTAssertTrue(pausedTwice)
        let again = await adapter.pause()
        XCTAssertFalse(again, "a resting take cannot rest again")
        _ = await adapter.stop()
    }

    func testATakeWithNoSongHasNoSongInTheState() async {
        let (_, adapter) = make()
        _ = await adapter.start(songID: "no such song")
        let s = await adapter.state()
        XCTAssertEqual(s.state, .recording)
        XCTAssertEqual(s.songId, "")
        _ = await adapter.stop()
    }
}
