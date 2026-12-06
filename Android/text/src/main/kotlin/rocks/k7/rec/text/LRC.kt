// LRC.kt: LRC lyrics as timed lines, merged onto a song's own sheet as `{{MM:SS.cc}}` codes.
// What reads wrong: an LRC's `[01:23.45]` would look like a chord or a section, hence `{{...}}`.
package rocks.k7.rec.text

import java.text.Normalizer
import kotlin.math.max

data class LrcLine(val t: Double, val text: String)

data class SungLine(val line: Int, val text: String)

sealed interface LrcTimecoding {
    /** The sheet with codes at the start of each placed line; `placed` fetched lines of `total` found one. */
    data class Ok(val lyrics: String, val placed: Int, val total: Int) : LrcTimecoding
    data object Empty : LrcTimecoding
}

object LRC {
    /** A sheet line at least this close to a fetched line is where its timecode goes. */
    const val TIMECODE_THRESHOLD = 0.5

    private val leadingStamp = rx("^\\s*\\[([0-9]{1,3}):([0-9]{1,2}(?:[.:][0-9]{1,3})?)\\]")
    private val wordStamp = rx("<[0-9]{1,3}:[0-9]{1,2}(?:[.:][0-9]{1,3})?>")
    private val offsetTag = rx("^\\s*\\[offset:\\s*([+-]?[0-9]+)\\s*\\]", ignoreCase = true, multiline = true)
    private val marks = rx("\\p{M}")
    private val notWord = rx("[^\\p{L}\\p{N}\\s]")

    /** The timed lines of an LRC file in time order; a line with several stamps is sung several times. */
    fun parse(source: String): List<LrcLine> {
        val offset = offsetTag.find(source)?.group(1)?.toDoubleOrNull()?.let { it / 1000 } ?: 0.0
        val out = mutableListOf<LrcLine>()
        for (raw in source.jsLines) {
            val stamps = mutableListOf<Double>()
            var rest = raw
            while (true) {
                val m = leadingStamp.find(rest) ?: break
                val min = m.group(1)?.toDoubleOrNull() ?: 0.0
                val sec = m.group(2)?.replace(':', '.')?.toDoubleOrNull() ?: 0.0
                stamps += min * 60 + sec
                rest = rest.substring(m.end)
            }
            val text = wordStamp.replace(rest, "").jsTrimmed
            if (stamps.isEmpty() || text.isEmpty()) continue
            for (s in stamps) out += LrcLine(max(0.0, s - offset), text)
        }
        // A stable sort, as JS's is: equal times keep file order.
        return out.sortedBy { it.t }
    }

    /** A line as the matcher compares it: no accents, no case, no punctuation, single spaces. */
    fun normalizeLine(line: String): String {
        val bare = marks.replace(Normalizer.normalize(line, Normalizer.Form.NFD), "").lowercase()
        val spaced = notWord.replace(bare, " ")
        return whitespaceRun.replace(spaced, " ").jsTrimmed
    }

    /** The sung lines of a chord sheet by line index: chords, tablature, sections and blanks left out. */
    fun lyricLines(lyrics: String): List<SungLine> {
        val raw = lyrics.jsLines
        val out = mutableListOf<SungLine>()
        for ((line, parsed) in ChordSheet.parse(lyrics).withIndex()) {
            if (parsed !is ParsedLine.Lyrics) continue
            val bare = LyricsTiming.strip(if (line < raw.size) raw[line] else "")
            if (ChordSheet.isTabLine(bare) || ChordSheet.looseChordLine(bare)) continue
            val text = normalizeLine(parsed.segments.joinToString("") { it.text })
            if (text.isNotEmpty()) out += SungLine(line, text)
        }
        return out
    }

    /** Writes an LRC's times into a sheet, touching nothing else; codes already there are replaced. */
    fun merge(lyrics: String, lrc: String): LrcTimecoding = timeLines(lyrics, parse(lrc))

    /** The same timing from a TIMED SHEET: its timed sung lines are the lines to place on `target`. */
    fun mergeTimedSheet(target: String, timedSheet: String): LrcTimecoding {
        val raw = timedSheet.jsLines
        val lines = mutableListOf<LrcLine>()
        for (l in lyricLines(timedSheet)) {
            LyricsTiming.timecode(if (l.line < raw.size) raw[l.line] else "")?.let { lines += LrcLine(it, l.text) }
        }
        return timeLines(target, lines)
    }

    // The one matcher both timings share: timed lines placed on a sheet's sung lines, in order.
    private fun timeLines(lyrics: String, timed: List<LrcLine>): LrcTimecoding {
        val lrc = timed.filter { normalizeLine(it.text).isNotEmpty() }
        if (lrc.isEmpty()) return LrcTimecoding.Empty
        if (lyrics.jsTrimmed.isEmpty()) {
            val text = lrc.joinToString("\n") { "${LyricsTiming.format(it.t)} ${it.text}" }
            return LrcTimecoding.Ok(text, lrc.size, lrc.size)
        }
        val raw = LyricsTiming.withoutTimecodes(lyrics).jsLines.toMutableList()
        val joinedText = raw.joinToString("\n")
        val lines = lyricLines(joinedText)
        val parsed = ChordSheet.parse(joinedText)
        // Two sheet lines may be sung as one only when nothing but chords stands between them.
        val joinable = lines.indices.map { k ->
            if (k + 1 >= lines.size) return@map false
            for (at in (lines[k].line + 1) until lines[k + 1].line) {
                if (parsed[at] is ParsedLine.Chords) continue
                if (!ChordSheet.looseChordLine(raw[at])) return@map false
            }
            true
        }
        val spans = LineAlign.alignSpans(
            lines.map { it.text }, lrc.map { normalizeLine(it.text) }, TIMECODE_THRESHOLD, joinable,
        )
        for (sp in spans) {
            val at = lines[sp.i].line
            val indent = leadingWhitespace(raw[at])
            raw[at] = indent + LyricsTiming.format(lrc[sp.j].t) + " " + raw[at].drop(indent.length)
        }
        return LrcTimecoding.Ok(raw.joinToString("\n"), spans.sumOf { it.nj }, lrc.size)
    }
}
