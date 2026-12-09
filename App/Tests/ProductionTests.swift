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

@MainActor
final class ProductionPublishTests: XCTestCase {
    private func setup(connected: Bool = true, fails: Bool = false) async throws -> (AppModel, ProductionLibrary, FakeRemoteFiles, URL) {
        let root = try tempFolder()
        let lib = ProductionLibrary(folder: root.appendingPathComponent("Productions"))
        let files = FakeRemoteFiles(fails: fails)
        let defaults = UserDefaults(suiteName: "pub-\(UUID().uuidString)")!
        let server = ServerAccount(files: files, defaults: defaults)
        server.host = "nas.local"
        if connected { await server.connect() }
        let model = AppModel(library: FakeSongLibrary(), server: server)
        model.productions = lib
        let wav = root.appendingPathComponent("Mix.wav")
        try makeWav(at: wav, seconds: 1, amp: 0.5)
        return (model, lib, files, wav)
    }

    func testNothingIsSentUntilAProductionIsPublished() async throws {
        let (model, lib, files, wav) = try await setup()
        lib.add([wav])
        await model.syncProductions()
        XCTAssertTrue(files.uploaded.entries.isEmpty)
    }

    func testPublishingSendsEveryVersionAndNotesThem() async throws {
        let (model, lib, files, wav) = try await setup()
        lib.add([wav]); lib.addVersion(wav, to: try XCTUnwrap(lib.productions.first))
        await model.setPublished(true, for: try XCTUnwrap(lib.productions.first))
        XCTAssertEqual(files.uploaded.entries.map(\.path), ["/Productions/Mix v1.wav", "/Productions/Mix v2.wav"])
        let p = try XCTUnwrap(lib.productions.first)
        XCTAssertTrue(p.published)
        XCTAssertTrue(p.pending.isEmpty)
        await model.syncProductions()
        XCTAssertEqual(files.uploaded.entries.count, 2, "a version is sent once")
    }

    func testANewVersionOfAPublishedProductionIsSentAtOnce() async throws {
        let (model, lib, files, wav) = try await setup()
        lib.add([wav])
        await model.setPublished(true, for: try XCTUnwrap(lib.productions.first))
        await model.addProductionVersion(wav, to: try XCTUnwrap(lib.productions.first))
        XCTAssertEqual(files.uploaded.entries.map(\.path), ["/Productions/Mix v1.wav", "/Productions/Mix v2.wav"])
    }

    func testAServerThatFailsLeavesTheVersionsWaitingAndARetrySendsThem() async throws {
        let (model, lib, files, wav) = try await setup()
        lib.add([wav])
        let down = FakeRemoteFiles(fails: true)
        let offline = AppModel(library: FakeSongLibrary(), server: ServerAccount(files: down, defaults: UserDefaults(suiteName: "x-\(UUID().uuidString)")!))
        XCTAssertNil(lib.setPublished(true, for: try XCTUnwrap(lib.productions.first)))
        await offline.syncProductions(announce: true)
        XCTAssertEqual(try XCTUnwrap(lib.productions.first).pending.count, 1)
        await model.syncProductions()
        XCTAssertEqual(files.uploaded.entries.count, 1)
        XCTAssertTrue(try XCTUnwrap(lib.productions.first).pending.isEmpty)
    }

    func testTwoProductionsOfOneNameNeverShareAServerName() async throws {
        let (model, lib, files, wav) = try await setup()
        lib.add([wav]); lib.add([wav])
        for p in lib.productions { await model.setPublished(true, for: try XCTUnwrap(lib.productions.first { $0.id == p.id })) }
        XCTAssertEqual(Set(files.uploaded.entries.map(\.path)).count, 2)
    }

    func testAPublishedStatusAndTheServerNameSurviveAReload() async throws {
        let (model, lib, _, wav) = try await setup()
        lib.add([wav])
        await model.setPublished(true, for: try XCTUnwrap(lib.productions.first))
        let again = ProductionLibrary(folder: URL(fileURLWithPath: try XCTUnwrap(lib.productions.first).versions[0].audioURL.deletingLastPathComponent().path))
        XCTAssertEqual(again.productions.first?.published, true)
        XCTAssertEqual(again.productions.first?.versions.first?.remote, "Mix v1.wav")
    }
}
