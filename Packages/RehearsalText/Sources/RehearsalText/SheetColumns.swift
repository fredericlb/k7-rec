// Cuts a sheet into columns of at most `rows` lines, for a screen that turns pages instead of scrolling.
// What a reader gets wrong: a column may end early, so a chord line or a section title stays with what follows it.
public enum SheetColumns {
    public static func split(_ lines: [ParsedLine], rows: Int) -> [Range<Int>] {
        let rows = max(rows, 2)
        var out: [Range<Int>] = []
        var start = 0
        while start < lines.count {
            var end = min(start + rows, lines.count)
            while end < lines.count, end - start > 1, leads(lines[end - 1]) { end -= 1 }
            out.append(start..<end)
            start = end
            // A column never opens on a blank line.
            while start < lines.count, lines[start] == .empty { start += 1 }
        }
        return out
    }

    private static func leads(_ line: ParsedLine) -> Bool {
        switch line {
        case .chords, .section: true
        default: false
        }
    }
}
