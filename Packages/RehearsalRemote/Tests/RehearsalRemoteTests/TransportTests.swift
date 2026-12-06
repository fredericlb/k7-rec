// The bytes: an HTTP request cut as the network cuts it, a response, the events of a state stream.
import Foundation
import Testing

@testable import RehearsalRemote

private func bytes(_ s: String) -> Data { Data(s.utf8) }

@Suite struct HTTPParserTests {
    @Test func readsARequestWithItsHeadersBodyAndQuery() {
        let raw = bytes("POST /remote/record?x=a%20b&y HTTP/1.1\r\nHost: k7\r\nAuthorization: Bearer abc \r\nContent-Length: 15\r\n\r\n{\"songId\":\"s1\"}")
        guard case .request(let r, let used) = HTTPParser.parse(raw) else { Issue.record("not parsed"); return }
        #expect(r.method == "POST" && r.path == "/remote/record")
        #expect(r.query == ["x": "a b", "y": ""])
        #expect(r.bearer == "abc")
        #expect(String(decoding: r.body, as: UTF8.self) == "{\"songId\":\"s1\"}")
        #expect(used == raw.count)
    }

    @Test func waitsForTheRestOfAHeadOrABody() {
        #expect(HTTPParser.parse(bytes("GET /x HTTP/1.1\r\nHost: k7\r\n")) == .needMore)
        #expect(HTTPParser.parse(bytes("POST /x HTTP/1.1\r\nContent-Length: 5\r\n\r\nab")) == .needMore)
    }

    @Test func takesTheFirstOfTwoRequestsInOneBufferAndSaysHowMuchItUsed() {
        let one = "GET /a HTTP/1.1\r\n\r\n", two = "GET /b HTTP/1.1\r\n\r\n"
        guard case .request(let r, let used) = HTTPParser.parse(bytes(one + two)) else { Issue.record("not parsed"); return }
        #expect(r.path == "/a" && used == one.utf8.count)
    }

    @Test func percentDecodesAPathAsUTF8() {
        guard case .request(let r, _) = HTTPParser.parse(bytes("GET /a%20b/O%C3%B9 HTTP/1.1\r\n\r\n")) else { Issue.record("not parsed"); return }
        #expect(r.path == "/a b/Où")
    }

    @Test func refusesWhatItDoesNotRead() {
        #expect(HTTPParser.parse(bytes("nonsense\r\n\r\n")) == .failure(status: 400))
        #expect(HTTPParser.parse(bytes("GET /x HTTP/1.1\r\nbad header\r\n\r\n")) == .failure(status: 400))
        #expect(HTTPParser.parse(bytes("PUT /x HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n")) == .failure(status: 501))
        #expect(HTTPParser.parse(bytes("PUT /x HTTP/1.1\r\nContent-Length: 999999\r\n\r\n")) == .failure(status: 413))
        #expect(HTTPParser.parse(Data(repeating: 65, count: HTTPParser.maxHead + 1)) == .failure(status: 431))
    }
}

@Suite struct ResponseTests {
    @Test func writesAStatusLengthAndSortedHeaders() {
        let text = String(decoding: HTTPResponse.json(409, ["error": "x"]).serialized(keepAlive: false), as: UTF8.self)
        #expect(text.hasPrefix("HTTP/1.1 409 Conflict\r\nContent-Length: 13\r\nConnection: close\r\nContent-Type: application/json\r\n\r\n"))
        #expect(text.hasSuffix("{\"error\":\"x\"}"))
    }

    @Test func anEventCarriesItsIdNameAndData() {
        let e = String(decoding: SSE.event(name: "state", json: bytes("{\"a\":1}"), id: 7), as: UTF8.self)
        #expect(e == "id: 7\nevent: state\ndata: {\"a\":1}\n\n")
    }
}

@Suite struct EventFeedTests {
    private func state(_ elapsed: Double) -> RemoteState { var s = RemoteState(); s.state = .recording; s.elapsed = elapsed; return s }

    @Test func sendsOnlyWhatChangedAndNumbersEachEvent() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var feed = EventFeed(now: t0)
        let first = feed.next(state(1), at: t0)
        #expect(first != nil && String(decoding: first!, as: UTF8.self).hasPrefix("id: 1\nevent: state\n"))
        #expect(feed.next(state(1), at: t0.addingTimeInterval(0.1)) == nil)
        let second = feed.next(state(2), at: t0.addingTimeInterval(0.2))
        #expect(String(decoding: second!, as: UTF8.self).contains("\"seq\":2"))
    }

    @Test func aQuietLinkGetsAHeartbeatEveryFifteenSeconds() {
        let t0 = Date(timeIntervalSince1970: 1000)
        var feed = EventFeed(now: t0)
        _ = feed.next(RemoteState(), at: t0)
        #expect(feed.next(RemoteState(), at: t0.addingTimeInterval(14)) == nil)
        #expect(feed.next(RemoteState(), at: t0.addingTimeInterval(15)) == SSE.heartbeat)
        #expect(feed.next(RemoteState(), at: t0.addingTimeInterval(16)) == nil)
    }
}
