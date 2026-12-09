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
        XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(lib.productions.first).latest.audioURL.path))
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
        XCTAssertFalse(FileManager.default.fileExists(atPath: p.latest.audioURL.path))
    }

    func testASharedFileKeptAsAProductionIsNotASong() async throws {
        let (lib, root) = try library()
        let wav = root.appendingPathComponent("jam.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        let songs = FakeSongLibrary()
        let model = AppModel(library: songs)
        model.productions = lib
        await model.openShared(wav)
        await model.keepShared(wav, as: .production)
        XCTAssertEqual(lib.productions.map(\.name), ["jam"])
        XCTAssertTrue(songs.imported.isEmpty)
        XCTAssertTrue(model.sharedProduction)
    }

    func testANewVersionIsNumberedAndTheLatestComesLast() throws {
        let (lib, root) = try library()
        let a = root.appendingPathComponent("mix.wav"), b = root.appendingPathComponent("mix-fixed.wav")
        try makeWav(at: a, seconds: 1, amp: 0.5)
        try makeWav(at: b, seconds: 2, amp: 0.5)
        lib.add([a])
        XCTAssertNil(lib.addVersion(b, to: try XCTUnwrap(lib.productions.first)))
        let p = try XCTUnwrap(lib.productions.first)
        XCTAssertEqual(p.versions.map(\.number), [1, 2])
        XCTAssertEqual(p.latest.number, 2)
        XCTAssertNotEqual(p.versions[0].audioURL, p.versions[1].audioURL)
        XCTAssertEqual(lib.productions.count, 1)
    }

    func testAVersionKeepsTheNameAcrossARenameAndAReload() throws {
        let (lib, root) = try library()
        let a = root.appendingPathComponent("mix.wav")
        try makeWav(at: a, seconds: 1, amp: 0.5)
        lib.add([a]); lib.addVersion(a, to: try XCTUnwrap(lib.productions.first))
        lib.rename(try XCTUnwrap(lib.productions.first), to: "Master")
        lib.addVersion(a, to: try XCTUnwrap(lib.productions.first))
        let again = ProductionLibrary(folder: root.appendingPathComponent("Productions"))
        XCTAssertEqual(again.productions.map(\.name), ["Master"])
        XCTAssertEqual(again.productions.first?.versions.map(\.number), [1, 2, 3])
    }

    func testAProductionMadeBeforeVersionsReadsAsVersionOne() throws {
        let root = try tempFolder().appendingPathComponent("Productions")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data("x".utf8).write(to: root.appendingPathComponent("old.m4a"))
        try Data(#"{"name":"Old","added":5,"file":"old.m4a"}"#.utf8).write(to: root.appendingPathComponent("old.json"))
        let lib = ProductionLibrary(folder: root)
        XCTAssertEqual(lib.productions.first?.versions.map(\.number), [1])
        XCTAssertEqual(lib.productions.first?.name, "Old")
    }

    func testASharedFileBecomesANewVersionOfAChosenProduction() async throws {
        let (lib, root) = try library()
        let a = root.appendingPathComponent("mix.wav"), b = root.appendingPathComponent("mix2.wav")
        try makeWav(at: a, seconds: 1, amp: 0.5)
        try makeWav(at: b, seconds: 1, amp: 0.5)
        lib.add([a])
        let model = AppModel(library: FakeSongLibrary())
        model.productions = lib
        await model.keepShared(b, as: .version(of: try XCTUnwrap(lib.productions.first)))
        XCTAssertEqual(lib.productions.count, 1)
        XCTAssertEqual(lib.productions.first?.latest.number, 2)
    }

    func testDeleteRemovesEveryVersion() throws {
        let (lib, root) = try library()
        let a = root.appendingPathComponent("mix.wav")
        try makeWav(at: a, seconds: 1, amp: 0.5)
        lib.add([a]); lib.addVersion(a, to: try XCTUnwrap(lib.productions.first))
        let p = try XCTUnwrap(lib.productions.first)
        lib.delete(p)
        XCTAssertTrue(p.versions.allSatisfy { !FileManager.default.fileExists(atPath: $0.audioURL.path) })
        XCTAssertTrue(lib.productions.isEmpty)
    }
}
