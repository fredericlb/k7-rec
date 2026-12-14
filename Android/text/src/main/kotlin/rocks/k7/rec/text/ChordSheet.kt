// ChordSheet.kt: classifies lyric text mixing "chords above lyrics" and inline `[C]` chords.
// Lyrics stay plain strings, parsing is for display.
package rocks.k7.rec.text

data class Segment(val chord: String?, val text: String)

sealed interface ParsedLine {
    data object Empty : ParsedLine
    data class Section(val label: String) : ParsedLine
    data class Chords(val text: String) : ParsedLine
    data class Lyrics(val segments: List<Segment>) : ParsedLine
}

object ChordSheet {
    /** The line a follow view puts at its top for the sung line `active`: the chords written over it come with it. */
    fun topLine(active: Int, lines: List<ParsedLine>): Int =
        if (lines.getOrNull(active) is ParsedLine.Lyrics && lines.getOrNull(active - 1) is ParsedLine.Chords) active - 1 else active

    private val extraToken = rx("^(?:\\||\\|\\||:\\||\\|:|x[0-9]+|[0-9]+x|N\\.?C\\.?|-|—)\\z", ignoreCase = true)
    private val tabLine = rx("""^[\sA-Ga-g#b|:\-–—0-9hpbrstx/\\~().^*=]+\z""")
    private val trailingMarks = rx("[*~.!,']+\\z")
    internal val bracketSection = rx("""^\s*[\[({]\s*([^\])}]+?)\s*[\])}]\s*\z""")
    internal val colonSection = rx("""^\s*([A-Za-z][A-Za-z0-9_ '#/\-]*?):\s*\z""")
    private val inlineChord = rx("""[\[(]([^\])]+)[\])]""")
    private val forceMarker = rx("""\s*%([ct])\s*\z""")

    /** A line of tablature: a string's name or a bar, then fret numbers and techniques over dashes. */
    fun isTabLine(line: String): Boolean {
        val t = line.jsTrimmed
        val dashes = t.count { it == '-' }
        return t.length >= 6 && t.contains('|') && dashes >= 3 && tabLine.test(t)
    }

    // A chord as a hand writes it on a sheet: `C**`, `G.`, the trailing marks being emphasis.
    private fun chordish(token: String): Boolean = Chord.isChord(trailingMarks.replace(token, ""))

    /** Looser than the renderer's test, for the sheets people type: `C**` is a chord line. */
    fun looseChordLine(line: String): Boolean {
        var saw = false
        for (tok in splitWhitespace(line)) {
            if (chordish(tok)) saw = true else if (!extraToken.test(tok) && tok != "/") return false
        }
        return saw
    }

    private fun isChordLine(line: String): Boolean {
        val tokens = splitWhitespace(line)
        if (tokens.isEmpty() || tokens[0].isEmpty()) return false
        var saw = false
        for (tok in tokens) {
            if (Chord.isChord(tok)) saw = true else if (!extraToken.test(tok)) return false
        }
        return saw
    }

    private fun parseLyricLine(line: String): List<Segment> {
        val segments = mutableListOf<Segment>()
        var last = 0
        var pending: String? = null
        for (m in inlineChord.findAll(line)) {
            val inner = m.group(1)
            if (inner == null || !Chord.isChord(inner)) continue
            val before = line.substring(last, m.start)
            if (!(pending == null && before.isEmpty())) segments += Segment(pending, before)
            pending = inner
            last = m.end
        }
        val tail = line.substring(last)
        if (pending != null || tail.isNotEmpty()) segments += Segment(pending, tail)
        if (segments.isEmpty()) segments += Segment(null, line)
        return segments
    }

    /** Raw lyric text split into classified lines for rendering. */
    fun parse(text: String): List<ParsedLine> = text.jsLines.map { raw ->
        var line = LyricsTiming.strip(raw)
        var force: Char? = null
        forceMarker.find(line)?.let { marker ->
            force = if (marker.group(1) == "c") 'c' else 't'
            line = line.substring(0, marker.start)
        }
        if (line.jsTrimmed.isEmpty()) return@map ParsedLine.Empty
        if (force != 'c') {
            bracketSection.find(line)?.group(1)?.let { if (!Chord.isChord(it)) return@map ParsedLine.Section(it) }
            colonSection.find(line)?.group(1)?.let {
                if (!isChordLine(line)) return@map ParsedLine.Section(it)
            }
        }
        if (force == 't') return@map ParsedLine.Lyrics(parseLyricLine(line))
        if (force == 'c' || isChordLine(line)) return@map ParsedLine.Chords(line)
        ParsedLine.Lyrics(parseLyricLine(line))
    }

    /** Every distinct chord symbol used in the text, in first-seen order. */
    fun collectChords(text: String): List<String> {
        val seen = LinkedHashSet<String>()
        for (line in parse(text)) when (line) {
            is ParsedLine.Chords -> splitWhitespace(line.text).filter { Chord.isChord(it) }.forEach { seen += it }
            is ParsedLine.Lyrics -> line.segments.forEach { seg -> seg.chord?.takeIf { it.isNotEmpty() }?.let { seen += it } }
            else -> {}
        }
        return seen.toList()
    }
}
