// Productions: an audio file is copied in under a name, renamed without touching its audio, listed newest first and removed.
import XCTest
@testable import K7Rec

@MainActor
final class ProductionTests: XCTestCase {
    private func library() throws -> (ProductionLibrary, URL) {
        let root = try tempFolder()
        return (ProductionLibrary(folder: root.appendingPathComponent("Productions")), root)
    }

    func testAnAudioFileIsCopiedInNamedForItsFile() throws {
        let (lib, root) = try library()
        let wav = root.appendingPathComponent("Mix v2.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        XCTAssertNil(lib.add([wav]))
        XCTAssertEqual(lib.productions.map(\.name), ["Mix v2"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(lib.productions.first).audioURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: wav.path), "the original stays")
    }

    func testAFileThatIsNotAudioIsRefused() throws {
        let (lib, root) = try library()
        let txt = root.appendingPathComponent("notes.txt")
        try Data("x".utf8).write(to: txt)
        XCTAssertNotNil(lib.add([txt]))
        XCTAssertTrue(lib.productions.isEmpty)
    }

    func testARenameSurvivesAReloadAndBlankKeepsTheName() throws {
        let (lib, root) = try library()
        let wav = root.appendingPathComponent("a.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        lib.add([wav])
        let p = try XCTUnwrap(lib.productions.first)
        XCTAssertNil(lib.rename(p, to: "  Final master "))
        XCTAssertNil(lib.rename(try XCTUnwrap(lib.productions.first), to: "   "))
        let again = ProductionLibrary(folder: root.appendingPathComponent("Productions"))
        XCTAssertEqual(again.productions.map(\.name), ["Final master"])
    }

    func testDeleteRemovesTheAudioAndItsRecord() throws {
        let (lib, root) = try library()
        let wav = root.appendingPathComponent("a.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        lib.add([wav])
        let p = try XCTUnwrap(lib.productions.first)
        lib.delete(p)
        XCTAssertTrue(lib.productions.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: p.audioURL.path))
    }

    func testASharedFileKeptAsAProductionIsNotASong() async throws {
        let (lib, root) = try library()
        let wav = root.appendingPathComponent("jam.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        let songs = FakeSongLibrary()
        let model = AppModel(library: songs)
        model.productions = lib
        await model.openShared(wav)
        await model.keepShared(asProduction: true)
        XCTAssertEqual(lib.productions.map(\.name), ["jam"])
        XCTAssertTrue(songs.imported.isEmpty)
        XCTAssertTrue(model.sharedProduction)
    }
}
