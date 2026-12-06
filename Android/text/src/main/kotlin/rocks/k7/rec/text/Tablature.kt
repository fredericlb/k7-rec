// Tablature.kt: ASCII guitar tab (`e|--0--2--|`) into systems of string lines.
// A character's column is its x, so alignment IS the data. A line may hold several systems side by side and
// words after one ("x2"): each system comes out on its own, and the words stay on their string (docs/text.md).
package rocks.k7.rec.text

data class TabEvent(val col: Int, val text: String, val kind: Kind) {
    enum class Kind { FRET, TECHNIQUE }
}

data class TabString(val label: String, val events: List<TabEvent>)

data class TabSystem(
    val strings: List<TabString>,
    val bars: List<Int>,
    val cols: Int,
    /** What followed each string's line in the text, "" when nothing did; one per string. */
    val comments: List<String> = emptyList(),
)

sealed interface TabNode {
    data object Empty : TabNode
    data class Section(val label: String) : TabNode
    data class Text(val text: String) : TabNode
    data class System(val system: TabSystem) : TabNode
}

object Tablature {
    private val label = rx("^\\s*([A-Ga-g][#b]?)?\\s*")
    private const val BODY_CHARS = "-|:0123456789hHpPbBrRsStTvVgGlLxXoO/\\~^()*.=<>"
    private const val NOTE_LETTERS = "ABCDEFGabcdefg"

    /** True if a line reads as one string of an ASCII tab (mostly dashes and frets), maybe several side by side. */
    fun looksLikeTabLine(line: String): Boolean = row(line) != null

    private class Piece(val piece: String, var comment: String = "")

    // A line of tab as written: one piece per system side by side, each with the words that follow it.
    private fun row(line: String): List<Piece>? {
        val u = line
        fun space(c: Char) = c == ' ' || c == '\t'
        fun edge(k: Int) = k >= u.length || space(u[k]) || u[k] == '-' || u[k] == '|'
        val out = mutableListOf<Piece>()
        var i = 0
        while (true) {
            while (i < u.length && space(u[i])) i++
            if (i >= u.length) break
            val start = i
            var j = i
            if (u[j] in NOTE_LETTERS && (edge(j + 1) || ((u[j + 1] == '#' || u[j + 1] == 'b') && edge(j + 2)))) {
                j += if (edge(j + 1)) 1 else 2
                var gap = 0
                while (j < u.length && space(u[j]) && gap < 2) { j++; gap++ }
            }
            val bodyStart = j
            while (j < u.length && u[j] in BODY_CHARS) j++
            val dashes = (bodyStart until j).count { u[it] == '-' }
            if (dashes >= 3 && dashes.toDouble() / maxOf(j - bodyStart, 1) >= 0.3) {
                out += Piece(u.substring(start, j))
                i = j
                continue
            }
            if (out.isEmpty()) return null
            // Not a piece: one word of the comment on the piece before it.
            var k = start
            while (k < u.length && !space(u[k])) k++
            val last = out.last()
            last.comment += (if (last.comment.isEmpty()) "" else " ") + u.substring(start, k)
            i = k
        }
        return out.ifEmpty { null }
    }

    // The label and where content starts, so a system's strings share one column grid.
    private fun splitLabel(line: String): Pair<String, Int> {
        val raw = label.find(line)?.value ?: ""
        return raw.filter { !it.isWhitespace() } to raw.length
    }

    private fun isDigit(c: Char) = c in '0'..'9'

    private fun parseStringLine(line: String, bodyStart: Int): Pair<List<TabEvent>, List<Int>> {
        val events = mutableListOf<TabEvent>()
        val bars = mutableListOf<Int>()
        var i = bodyStart
        while (i < line.length) {
            val ch = line[i]
            val col = i - bodyStart
            when {
                ch == '-' || ch == ' ' -> i++
                ch == '|' -> { bars += col; i++ }
                isDigit(ch) -> {
                    var j = i + 1
                    while (j < line.length && isDigit(line[j])) j++
                    events += TabEvent(col, line.substring(i, j), TabEvent.Kind.FRET)
                    i = j
                }
                else -> { events += TabEvent(col, ch.toString(), TabEvent.Kind.TECHNIQUE); i++ }
            }
        }
        return events to bars
    }

    private fun buildSystem(lines: List<String>): TabSystem {
        val bodyStart = lines.maxOfOrNull { splitLabel(it).second } ?: 0
        val strings = mutableListOf<TabString>()
        val bars = sortedSetOf<Int>()
        var cols = 0
        for (line in lines) {
            val (events, lineBars) = parseStringLine(line, bodyStart)
            strings += TabString(splitLabel(line).first, events)
            bars += lineBars
            cols = maxOf(cols, line.length - bodyStart)
        }
        return TabSystem(strings, bars.toList(), cols)
    }

    /** Raw tab text into classified nodes; a SYSTEM is a run of consecutive string lines. */
    fun parse(text: String): List<TabNode> {
        val nodes = mutableListOf<TabNode>()
        var run = mutableListOf<List<Piece>>()
        fun flush() {
            val width = run.maxOfOrNull { it.size } ?: 0
            for (k in 0 until width) {
                val rows = run.filter { k < it.size }.map { it[k] }
                nodes += TabNode.System(buildSystem(rows.map { it.piece }).copy(comments = rows.map { it.comment }))
            }
            run = mutableListOf()
        }
        for (line in text.jsLines) {
            row(line)?.let { run += it; continue }
            flush()
            val b = ChordSheet.bracketSection.find(line)?.group(1)
            val c = ChordSheet.colonSection.find(line)?.group(1)
            nodes += when {
                line.jsTrimmed.isEmpty() -> TabNode.Empty
                b != null -> TabNode.Section(b)
                c != null -> TabNode.Section(c)
                else -> TabNode.Text(line)
            }
        }
        flush()
        return nodes
    }
}
