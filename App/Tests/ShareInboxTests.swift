import Testing
import Foundation
@testable import K7Rec

@Suite struct ShareInboxTests {
    private func inbox() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    @Test func waitingListsFilesOfEverySubfolder() throws {
        let folder = try inbox()
        for name in ["a", "b"] {
            let sub = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
            try Data([1]).write(to: sub.appendingPathComponent("\(name).mp3"))
        }
        #expect(Set(ShareInbox.waiting(in: folder).map(\.lastPathComponent)) == ["a.mp3", "b.mp3"])
        #expect(ShareInbox.waiting(in: nil).isEmpty)
    }

    @Test func removingAFileTakesItsFolder() throws {
        let folder = try inbox()
        let sub = folder.appendingPathComponent("x", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let file = sub.appendingPathComponent("a.mp3")
        try Data([1]).write(to: file)
        #expect(ShareInbox.isInbox(file, in: folder))
        ShareInbox.remove(file)
        #expect(!FileManager.default.fileExists(atPath: sub.path))
        #expect(!ShareInbox.isInbox(folder.deletingLastPathComponent().appendingPathComponent("o.mp3"), in: folder))
    }
}
