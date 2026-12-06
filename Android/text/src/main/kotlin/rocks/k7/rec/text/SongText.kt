// SongText.kt: the song screen's pure text logic: transposed lines, the line being sung, chord runs, tab blocks.
// What a reader gets wrong: a timecode stays in the file; display lines are stripped, indexes are the file's.
package rocks.k7.rec.text

/** A piece of a tab as the Tab view lays it out: a line, or systems that may stand side by side. */
sealed interface TabBlock {
    data class Node(val node: TabNode) : TabBlock
    data class Systems(val systems: List<TabSystem>) : TabBlock
}

/** A chord line cut into runs, each either a chord or what lies between (spaces, a repeat mark). */
data class ChordRun(val text: String, val chord: Boolean)

object SongText {
    /** A parsed line moved by `semitones`; section labels and plain words stay. */
    fun transposed(line: ParsedLine, semitones: Int): ParsedLine {
        if (semitones == 0) return line
        return when (line) {
            is ParsedLine.Chords -> ParsedLine.Chords(transposeLine(line.text, semitones))
            is ParsedLine.Lyrics -> ParsedLine.Lyrics(
                line.segments.map { Segment(it.chord?.let { c -> Chord.transpose(c, semitones) }, it.text) },
            )
            else -> line
        }
    }

    /** The text's lines as shown: one per file line, timecodes taken off. */
    fun displayLines(text: String, semitones: Int): List<ParsedLine> =
        ChordSheet.parse(text).map { transposed(it, semitones) }

    /** The line sung at `seconds` (the file's line index), null before the first timed line. */
    fun activeLine(text: String, seconds: Double): Int? = LyricsTiming.lineAt(LyricsTiming.byLine(text), seconds)

    /** Which of `count` equal parts of `length` seconds holds `seconds`, the last one past the end; null with no length. */
    fun spread(count: Int, seconds: Double, length: Double): Int? {
        if (count <= 0 || length <= 0) return null
        return minOf(count - 1, maxOf(0, (seconds / length * count).toInt()))
    }

    /** The line a take is at after `seconds`: by the timecodes when there are any (`timed`), else spread over `length`. */
    fun takeLine(text: String, seconds: Double, length: Double): Pair<Int, Boolean>? {
        val timing = LyricsTiming.byLine(text)
        if (timing.isNotEmpty()) return LyricsTiming.lineAt(timing, seconds)?.let { it to true }
        val lines = ChordSheet.parse(text)
        val sung = lines.indices.filter { i ->
            when (lines[i]) {
                is ParsedLine.Chords -> true
                is ParsedLine.Lyrics -> i == 0 || lines[i - 1] !is ParsedLine.Chords
                else -> false
            }
        }
        val k = spread(sung.size, seconds, length) ?: return null
        return sung[k] to false
    }

    /** Where a tap on a timed line seeks: `lead` seconds early, never before the start. */
    fun seekTime(line: Int, text: String, lead: Double): Double? =
        LyricsTiming.byLine(text).firstOrNull { it.line == line }?.let { maxOf(0.0, it.t - lead) }

    fun chordRuns(line: String): List<ChordRun> {
        val out = mutableListOf<ChordRun>()
        val current = StringBuilder()
        var inWord = false
        fun flush() {
            if (current.isEmpty()) return
            val isChord = inWord && Chord.isChord(current.toString())
            val last = out.lastOrNull()
            if (!isChord && last != null && !last.chord) out[out.size - 1] = ChordRun(last.text + current, false)
            else out += ChordRun(current.toString(), isChord)
            current.clear()
        }
        for (ch in line) {
            val word = !ch.isWhitespace()
            if (word != inWord) { flush(); inWord = word }
            current.append(ch)
        }
        flush()
        return out
    }

    /** Every chord the song uses, moved, each once: the chords text first, then the lyrics' inline ones. */
    fun diagramChords(chords: String, lyrics: String, semitones: Int): List<String> {
        val seen = LinkedHashSet<String>()
        for (symbol in ChordSheet.collectChords(chords) + ChordSheet.collectChords(lyrics)) {
            val moved = Chord.transpose(symbol, semitones)
            if (Chord.parse(moved) != null) seen += moved
        }
        return seen.toList()
    }

    /** The tab's nodes split at the first system: a header (title, tuning, legend) folds away, the body is drawn. */
    fun tabParts(nodes: List<TabNode>): Pair<List<TabNode>, List<TabNode>> {
        val first = nodes.indexOfFirst { it is TabNode.System }
        if (first <= 0) return emptyList<TabNode>() to nodes
        val header = nodes.subList(0, first)
        val worded = header.any { it is TabNode.Section || it is TabNode.Text }
        return if (worded) header to nodes.subList(first, nodes.size) else emptyList<TabNode>() to nodes
    }

    /** The nodes with the systems that have no text between them gathered, blank lines between them dropped. */
    fun tabBlocks(nodes: List<TabNode>): List<TabBlock> {
        val out = mutableListOf<TabBlock>()
        var blanks = 0
        fun blank(n: Int) { repeat(n) { out += TabBlock.Node(TabNode.Empty) } }
        for (node in nodes) {
            val last = out.lastOrNull()
            if (node is TabNode.System) {
                if (last is TabBlock.Systems) {
                    out[out.size - 1] = TabBlock.Systems(last.systems + node.system)
                } else {
                    blank(blanks)
                    out += TabBlock.Systems(listOf(node.system))
                }
                blanks = 0
            } else if (node == TabNode.Empty && last is TabBlock.Systems) {
                blanks++
            } else {
                blank(blanks)
                blanks = 0
                out += TabBlock.Node(node)
            }
        }
        blank(blanks)
        return out
    }

    /** A tab system as a screen reader says it: each string's label then its frets and techniques, in order. */
    fun tabSpoken(system: TabSystem): String =
        system.strings.mapIndexed { r, string ->
            val comment = system.comments.getOrNull(r)?.takeIf { it.isNotEmpty() }
            (listOf(string.label.ifEmpty { "string" }) + string.events.map { it.text } + listOfNotNull(comment)).joinToString(" ")
        }.joinToString(", ")
}
