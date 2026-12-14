import Testing
@testable import RehearsalText

@Suite struct FollowTopTests {
    @Test func theChordsOverTheSungLineStayWithIt() {
        let lines: [ParsedLine] = [.section(label: "Verse"), .chords(text: "C  G"), .lyrics(segments: []), .lyrics(segments: [])]
        #expect(ParsedLine.top(of: 2, in: lines) == 1)
        #expect(ParsedLine.top(of: 3, in: lines) == 3)
        #expect(ParsedLine.top(of: 1, in: lines) == 1)
        #expect(ParsedLine.top(of: 0, in: lines) == 0)
        #expect(ParsedLine.top(of: 9, in: lines) == 9)
    }
}
