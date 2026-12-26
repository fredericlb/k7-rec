import Testing
@testable import RehearsalText

@Suite struct SheetColumnsTests {
    @Test func aChordLineStaysWithItsWords() {
        let lines = ChordSheet.parse("Am\none\nC\ntwo\n\nG\nthree")
        #expect(SheetColumns.split(lines, rows: 3) == [0..<2, 2..<5, 5..<7])
    }

    @Test func aBlankLineNeverOpensAColumn() {
        let lines = ChordSheet.parse("one\ntwo\n\nthree")
        #expect(SheetColumns.split(lines, rows: 2) == [0..<2, 3..<4])
    }
}
