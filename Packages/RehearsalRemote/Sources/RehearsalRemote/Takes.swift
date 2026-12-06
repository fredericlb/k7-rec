// Takes.swift: the takes a K7 offers to a phone, and the ranged reading of a take's audio file.
// What a reader gets wrong: a phone names a take by its id and never a path, so no route reaches a file that is not a
// take's own audio; and a range is the phone's to ask again after a cut, so the digest of the WHOLE file comes with it.
import CryptoKit
import Foundation

/// What a list of takes says of each; the record itself is fetched by id.
public struct RemoteTake: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var songId: String
    /// Epoch seconds, as the records write it.
    public var createdAt: Double
    public var duration: Double
    /// The audio file's name under the takes folder, which the record's `audioPath` repeats.
    public var audioName: String
    public var size: Int64

    public init(id: String, title: String, songId: String, createdAt: Double, duration: Double, audioName: String, size: Int64) {
        (self.id, self.title, self.songId, self.createdAt, self.duration, self.audioName, self.size) = (id, title, songId, createdAt, duration, audioName, size)
    }
}

public enum ByteRange: Equatable, Sendable {
    case whole
    case partial(offset: Int64, length: Int64)
    /// The offset is at or past the end of the file.
    case unsatisfiable

    /// Reads `Range: bytes=a-b`, `bytes=a-` and `bytes=-n` against a file of `size` bytes; anything else is the whole file.
    public static func parse(_ header: String?, size: Int64) -> ByteRange {
        guard let header, header.hasPrefix("bytes="), !header.contains(",") else { return .whole }
        let spec = header.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard spec.count == 2 else { return .whole }
        let first = Int64(spec[0]), last = Int64(spec[1])
        switch (first, last) {
        case let (a?, b?):
            guard a >= 0, b >= a else { return .whole }
            return a >= size ? .unsatisfiable : .partial(offset: a, length: min(b, size - 1) - a + 1)
        case let (a?, nil):
            guard a >= 0 else { return .whole }
            return a >= size ? .unsatisfiable : .partial(offset: a, length: size - a)
        case let (nil, n?):
            guard n > 0 else { return .unsatisfiable }
            let take = min(n, size)
            return size == 0 ? .unsatisfiable : .partial(offset: size - take, length: take)
        default: return .whole
        }
    }
}

/// A file the transport streams after a head the service wrote: `length` bytes from `offset`.
public struct RemoteFile: Sendable, Equatable {
    public var status: Int
    public var headers: [String: String]
    public var url: URL
    public var offset: Int64
    public var length: Int64

    public func head(keepAlive: Bool) -> Data { HTTPResponse.head(status: status, headers: headers, contentLength: length, keepAlive: keepAlive) }
}

public enum FileDigest {
    /// SHA-256 of a file in lower-case hex, read in blocks.
    public static func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
