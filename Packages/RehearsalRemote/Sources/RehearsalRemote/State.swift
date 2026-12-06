// State.swift: what the phone is told about the recording, the songs it can pick, and how a stream of that state is cut.
// What a reader gets wrong: a field here is a promise to Android; the names are the wire's (docs/remote.md).
import Foundation

public enum RecordingPhase: String, Codable, Sendable { case idle, recording, paused }

/// Why a take rests when it does: the person's own pause, or something the K7's system did.
public enum RestCause: String, Codable, Sendable { case user, inputLost, interrupted }

public struct RemoteState: Codable, Equatable, Sendable {
    public var state: RecordingPhase = .idle
    public var elapsed: Double = 0
    /// The input level, 0 to 1 on the decibel scale the K7 draws.
    public var level: Double = 0
    public var songId: String = ""
    public var songTitle: String = ""
    public var pauseCause: RestCause?
    /// Why the last start or stop failed, in words a person can act on.
    public var failure: String?
    /// The take saved by the last stop.
    public var takeId: String?
    /// The last seconds of the running take, levelled 0 to 1, and the take time at the left edge.
    public var samples: [Double] = []
    public var windowStart: Double = 0
    public var moments: Int = 0
    /// The name of the phone that started the running take.
    public var controller: String?
    /// The count of events sent on this stream; a client that sees it go backwards has reconnected to a new K7 session.
    public var seq: Int = 0

    public init() {}
}

public struct RemoteSong: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var artist: String
    public init(id: String, title: String, artist: String) { (self.id, self.title, self.artist) = (id, title, artist) }
}

/// Decides when a state is worth sending: when it changed, and a comment now and then so a silent link is seen to live.
public struct EventFeed: Sendable {
    public static let heartbeatEvery: TimeInterval = 15
    private var last: RemoteState?
    private var lastSent: Date
    private var count = 0

    public init(now: Date = Date()) { lastSent = now }

    /// The bytes to send now for `state`, or nil when nothing is due.
    public mutating func next(_ state: RemoteState, at now: Date = Date()) -> Data? {
        var compared = state
        compared.seq = 0
        if compared != last {
            last = compared
            lastSent = now
            count += 1
            var sent = state
            sent.seq = count
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return SSE.event(name: "state", json: (try? encoder.encode(sent)) ?? Data("{}".utf8), id: count)
        }
        if now.timeIntervalSince(lastSent) >= Self.heartbeatEvery {
            lastSent = now
            return SSE.heartbeat
        }
        return nil
    }
}
