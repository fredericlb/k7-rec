// Library.swift: what the iPhone holds to send: records by name, files by relative path, hashed once per change.
// What a reader gets wrong: a file still in iCloud is skipped, never sent half; the model and database are not here.
import Foundation

public struct LocalFile: Equatable, Sendable {
    public var path: String
    public var url: URL
    public var size: Int64
    public var hash: String
}

/// Remembers a file's hash for its size and modification time, so only a changed file is read again.
public protocol FileHashCache: Sendable {
    func hash(path: String, size: Int64, modified: Double) -> String?
    func store(_ hash: String, path: String, size: Int64, modified: Double)
}

public final class MemoryHashCache: FileHashCache, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]
    public init() {}
    private func key(_ p: String, _ s: Int64, _ m: Double) -> String { "\(p)|\(s)|\(m)" }
    public func hash(path: String, size: Int64, modified: Double) -> String? {
        lock.lock(); defer { lock.unlock() }
        return values[key(path, size, modified)]
    }
    public func store(_ hash: String, path: String, size: Int64, modified: Double) {
        lock.lock(); values[key(path, size, modified)] = hash; lock.unlock()
    }
}

public struct LibraryScan: Sendable {
    public var files: [String: LocalFile]
    /// Files left out because iCloud has not delivered them yet.
    public var notDownloaded: Int

    /// The files under `root`'s `Songs` and `Takes` folders, keyed by their path relative to `root`.
    public static func scan(root: URL, cache: FileHashCache) throws -> LibraryScan {
        var out: [String: LocalFile] = [:]
        var missing = 0
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey]
        let base = root.standardizedFileURL.path
        for folder in ["Songs", "Takes"] {
            let dir = root.appendingPathComponent(folder, isDirectory: true)
            guard let walker = fm.enumerator(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in walker {
                let values = try? url.resourceValues(forKeys: Set(keys))
                guard values?.isRegularFile == true else { continue }
                if let status = values?.ubiquitousItemDownloadingStatus, status != .current { missing += 1; continue }
                let full = url.standardizedFileURL.path
                guard full.hasPrefix(base + "/") else { continue }
                // NFC, as the records spell their paths: the disk may keep the decomposed form.
                let path = String(full.dropFirst(base.count + 1)).precomposedStringWithCanonicalMapping
                let size = Int64(values?.fileSize ?? 0)
                let modified = values?.contentModificationDate?.timeIntervalSince1970 ?? 0
                let hash: String
                if let known = cache.hash(path: path, size: size, modified: modified) {
                    hash = known
                } else {
                    hash = try PushProof.sha256(of: url)
                    cache.store(hash, path: path, size: size, modified: modified)
                }
                out[path] = LocalFile(path: path, url: url, size: size, hash: hash)
            }
        }
        return LibraryScan(files: out, notDownloaded: missing)
    }
}
