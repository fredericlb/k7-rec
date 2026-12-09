// The App Group folder where the share extension leaves audio files for the app (docs/app.md, "Sharing in").
import Foundation

enum ShareInbox {
    static let group = "group.rocks.k7.rec"

    static func folder(in root: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)) -> URL? {
        root?.appendingPathComponent("Inbox", isDirectory: true)
    }

    /// The files waiting, oldest first.
    static func waiting(in folder: URL? = folder()) -> [URL] {
        guard let folder, let subs = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey]) else { return [] }
        let files = subs.flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)) ?? [] }
        return files.sorted { ((try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) < ((try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast) }
    }

    /// True when `url` is a file of this inbox, whose folder goes once the file is handled.
    static func isInbox(_ url: URL, in folder: URL? = folder()) -> Bool {
        guard let folder else { return false }
        return url.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path + "/")
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
