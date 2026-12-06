// The Songs list's tag chips: the tags in use once each, and the songs that carry every picked tag.
import XCTest
@testable import K7Rec

final class TagFilterTests: XCTestCase {
    private let songs = [
        K7Rec.Song(id: "a", title: "a", artist: "", tags: ["Rock", "drop D"]),
        K7Rec.Song(id: "b", title: "b", artist: "", tags: ["rock"]),
        K7Rec.Song(id: "c", title: "c", artist: "", tags: []),
    ]

    func testTagsAreListedOnceWhateverTheirCase() { XCTAssertEqual(songs.allTags, ["drop D", "Rock"]) }

    func testNoPickedTagKeepsEverySong() { XCTAssertEqual(songs.tagged([]).map(\.id), ["a", "b", "c"]) }

    func testASongMustCarryEveryPickedTag() {
        XCTAssertEqual(songs.tagged(["rock"]).map(\.id), ["a", "b"])
        XCTAssertEqual(songs.tagged(["Rock", "drop d"]).map(\.id), ["a"])
        XCTAssertTrue(songs.tagged(["jazz"]).isEmpty)
    }
}
