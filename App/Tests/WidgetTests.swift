import XCTest
@testable import K7Rec

final class WidgetTests: XCTestCase {
    func testALinkReadsBackAsItself() {
        XCTAssertEqual(K7Link(K7Link.record.url), .record)
        XCTAssertEqual(K7Link(K7Link.song("a b/c?").url), .song("a b/c?"))
        XCTAssertNil(K7Link(URL(string: "k7rec://shared")!))
        XCTAssertNil(K7Link(URL(string: "https://record")!))
    }

    func testTheListIsWrittenOnceAndFilteredByTagWhateverItsCase() {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: file) }
        let songs = [WidgetSong(id: "1", title: "A", artist: "", tags: ["Live"]), WidgetSong(id: "2", title: "B", artist: "", tags: ["live", "new"])]
        XCTAssertTrue(WidgetSongs.write(songs, to: file))
        XCTAssertFalse(WidgetSongs.write(songs, to: file))
        XCTAssertEqual(WidgetSongs.tags(WidgetSongs.read(file)), ["Live", "new"])
        XCTAssertEqual(WidgetSongs.tagged(songs, "LIVE").map(\.id), ["1", "2"])
        XCTAssertEqual(WidgetSongs.tagged(songs, "new").map(\.id), ["2"])
        XCTAssertEqual(WidgetSongs.tagged(songs, nil).count, 2)
    }

    @MainActor func testTheRecordLinkStartsATakeAndShowsIt() async {
        let model = AppModel()
        await model.openShared(K7Link.record.url)
        XCTAssertTrue(model.recording)
        XCTAssertTrue(model.recorderOpen)
    }

    @MainActor func testASongLinkAsksTheSongsTabToOpenIt() async {
        let model = AppModel()
        await model.openShared(K7Link.song("2").url)
        XCTAssertEqual(model.sharedSong, "2")
    }
}
