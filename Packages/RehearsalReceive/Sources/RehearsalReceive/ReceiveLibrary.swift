// The library a push fills: records, files and their hashes under one folder, and the songs read back from the records.
// What a reader gets wrong: nothing is removed before a commit, and a file moves into place only once its hash matches.
import Foundation
import RehearsalPush
import RehearsalStore

public struct ReceivedSong: Identifiable, Sendable {
    public var id: String { song.id }
    public var song: Song
    public var chords = ""
    public var lyrics = ""
    public var audio: URL?
}

public final class ReceiveLibrary: @unchecked Sendable {
    struct Entry: Codable { var size: Int64; var hash: String }
    static let part = ".part"

    public let root: URL
    private let lock = NSLock()
    private var index: [String: Entry]
    private var fm: FileManager { .default }
    private var records: URL { root.appendingPathComponent("Records", isDirectory: true) }
    private var indexURL: URL { root.appendingPathComponent("index.json") }

    public init(root: URL) {
        self.root = root
        let saved = try? Data(contentsOf: root.appendingPathComponent("index.json"))
        index = saved.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    /// Under Songs/ or Takes/, no `..`, no empty part, no backslash or NUL.
    static func validPath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.contains("\\") && !path.contains("\0") && !path.hasSuffix(part) && parts.count >= 2
            && (parts[0] == "Songs" || parts[0] == "Takes") && !parts.contains { $0.isEmpty || $0 == "." || $0 == ".." }
    }

    static func validRecord(_ name: String) -> Bool {
        (name.hasPrefix("song-") || name.hasPrefix("take-")) && name.hasSuffix(".json") && !name.contains("/")
    }

    private func size(_ url: URL) -> Int64? { (try? fm.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value }

    private func walk() -> [String: URL] {
        var out: [String: URL] = [:]
        let base = root.resolvingSymlinksInPath().path
        for folder in ["Songs", "Takes"] {
            guard let walker = fm.enumerator(at: root.appendingPathComponent(folder), includingPropertiesForKeys: [.isRegularFileKey]) else { continue }
            for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                out[String(url.resolvingSymlinksInPath().path.dropFirst(base.count + 1)).precomposedStringWithCanonicalMapping] = url
            }
        }
        return out
    }

    /// What `GET /manifest` answers; a file the system has purged is left out, so it is sent again.
    func manifest() -> Data {
        lock.withLock {
            var names: [String: String] = [:]
            for name in (try? fm.contentsOfDirectory(atPath: records.path)) ?? [] where Self.validRecord(name) {
                if let data = try? Data(contentsOf: records.appendingPathComponent(name)) { names[name] = PushProof.sha256(data) }
            }
            var files: [String: [String: Any]] = [:], partial: [String: Int64] = [:]
            for (path, url) in walk() {
                guard let held = size(url) else { continue }
                if path.hasSuffix(Self.part) { partial[String(path.dropLast(Self.part.count))] = held }
                else if let e = index[path], e.size == held { files[path] = ["size": e.size, "hash": e.hash] }
            }
            let body: [String: Any] = ["records": names, "files": files, "partial": partial]
            return (try? JSONSerialization.data(withJSONObject: body)) ?? Data("{}".utf8)
        }
    }

    /// False when the record does not decode, and nothing changes then.
    func putRecord(_ name: String, _ data: Data) -> Bool {
        if name.hasPrefix("song-"), (try? JSONDecoder().decode(SongRecordFile.self, from: data)) == nil { return false }
        return lock.withLock {
            try? fm.createDirectory(at: records, withIntermediateDirectories: true)
            return (try? data.write(to: records.appendingPathComponent(name), options: .atomic)) != nil
        }
    }

    func partURL(_ path: String) -> URL { root.appendingPathComponent(path + Self.part) }

    func heldBytes(_ path: String) -> Int64 { size(partURL(path)) ?? 0 }

    /// Moves a whole `.part` into place when its hash is the announced one; a wrong one is dropped.
    func finish(_ path: String, hash: String) -> Bool {
        let part = partURL(path), target = root.appendingPathComponent(path)
        guard (try? PushProof.sha256(of: part)) == hash, let bytes = size(part) else {
            try? fm.removeItem(at: part)
            return false
        }
        return lock.withLock {
            try? fm.removeItem(at: target)
            guard (try? fm.moveItem(at: part, to: target)) != nil else { return false }
            index[path] = Entry(size: bytes, hash: hash)
            saveIndex()
            return true
        }
    }

    /// Removes every record and file the sender no longer holds.
    func commit(records keep: Set<String>, files: Set<String>) -> (records: [String], files: Int) {
        lock.withLock {
            let gone = ((try? fm.contentsOfDirectory(atPath: records.path)) ?? []).filter { Self.validRecord($0) && !keep.contains($0) }
            for name in gone { try? fm.removeItem(at: records.appendingPathComponent(name)) }
            var removed = 0
            for (path, url) in walk() where !files.contains(path) {
                if (try? fm.removeItem(at: url)) != nil, !path.hasSuffix(Self.part) { removed += 1 }
            }
            index = index.filter { files.contains($0.key) }
            saveIndex()
            return (gone.sorted(), removed)
        }
    }

    private func saveIndex() { try? JSONEncoder().encode(index).write(to: indexURL, options: .atomic) }

    /// The songs of the records, favourites first, then by title.
    public func songs() -> [ReceivedSong] {
        let names = (try? fm.contentsOfDirectory(atPath: records.path)) ?? []
        let all = names.filter { $0.hasPrefix("song-") }.compactMap { name -> ReceivedSong? in
            guard let data = try? Data(contentsOf: records.appendingPathComponent(name)),
                  let record = try? JSONDecoder().decode(SongRecordFile.self, from: data), record.song.source == .file else { return nil }
            var song = ReceivedSong(song: record.song)
            let folder = root.appendingPathComponent("Songs", isDirectory: true)
            for file in record.files where Self.validPath("Songs/" + file.path) {
                let url = folder.appendingPathComponent(file.path)
                switch file.kind {
                case .chords: song.chords = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                case .lyrics: song.lyrics = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
                case .audio: if fm.fileExists(atPath: url.path) { song.audio = url }
                case .tabs, .sheet: break
                }
            }
            return song
        }
        return all.sorted {
            if $0.song.favorite != $1.song.favorite { return $0.song.favorite }
            return $0.song.title.localizedCaseInsensitiveCompare($1.song.title) == .orderedAscending
        }
    }
}

/// The bytes of `song-<id>.json` as the iPhone writes them (docs/sync.md).
struct SongRecordFile: Decodable {
    var song: Song
    var files: [SongFile]
}
