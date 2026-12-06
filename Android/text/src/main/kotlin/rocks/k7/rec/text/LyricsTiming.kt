// LyricsTiming.kt: `{{MM:SS.cc}}` timecodes written IN a sheet's lines, and the line sung at a time.
// A timecode is not text: `strip` takes it off, with its one space, before any line is read.
package rocks.k7.rec.text

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/** A line index and the second it starts. */
data class LineTime(val line: Int, val t: Double)

/** A timing stored BESIDE the text: the line index it had, its normalised text, and its seconds. */
data class StoredTiming(val line: Int, val text: String, val t: Double)

object LyricsTiming {
    private const val CODE_PATTERN = "\\{\\{\\s*([0-9]{1,3}):([0-5][0-9](?:\\.[0-9]{1,3})?)\\s*\\}\\}"
    private val code = rx(CODE_PATTERN)
    private val spacedCode = rx("$CODE_PATTERN ?")
    private val trailingSpace = rx("\\s+\\z")

    /** The line without its timecodes, which is what every reader but the player sees. */
    fun strip(line: String): String = trailingSpace.replace(spacedCode.replace(line, ""), "")

    /** The first timecode on a line, in seconds, or null. */
    fun timecode(line: String): Double? {
        val m = code.find(line) ?: return null
        val minutes = m.group(1)?.toDoubleOrNull() ?: return null
        val seconds = m.group(2)?.toDoubleOrNull() ?: return null
        return minutes * 60 + seconds
    }

    /** `{{MM:SS.cc}}` for a time in seconds, to the hundredth, rounded down. */
    fun format(seconds: Double): String {
        val cs = if (seconds.isFinite()) min(max(0.0, floor(seconds * 100 + 1e-6)), 1e12).toLong() else 0L
        val s = cs / 100
        fun pad(n: Long) = if (n < 10) "0$n" else "$n"
        return "{{${pad(s / 60)}:${pad(s % 60)}.${pad(cs % 100)}}}"
    }

    /** Each timed line's start by line index, read off the codes in the text, in line order. */
    fun byLine(lyrics: String): List<LineTime> =
        lyrics.jsLines.mapIndexedNotNull { i, line -> timecode(line)?.let { LineTime(i, it) } }

    /** The lyrics with every timecode taken off, every untimed line exactly as it was. */
    fun withoutTimecodes(lyrics: String): String =
        lyrics.jsLines.joinToString("\n") { if (timecode(it) == null) it else strip(it) }

    fun hasTimecodes(lyrics: String): Boolean = byLine(lyrics).isNotEmpty()

    /** Stored timings laid onto the lyrics as they are now: an edited line loses its time. */
    fun fromStored(lyrics: String, timings: List<StoredTiming>): List<LineTime> {
        val lines = LRC.lyricLines(lyrics)
        val stored = timings.withIndex().sortedWith(compareBy({ it.value.line }, { it.index })).map { it.value }
        val pairs = LineAlign.alignLines(lines.map { it.text }, stored.map { it.text }, threshold = 1.0)
        return pairs.map { (i, j) -> LineTime(lines[i].line, stored[j].t) }
    }

    /** The line being sung at `seconds`: the last one whose time has come, or null before the first. */
    fun lineAt(byLine: List<LineTime>, seconds: Double): Int? {
        var best: Int? = null
        var bestT = -1.0
        for (e in byLine) if (e.t <= seconds && e.t >= bestT) {
            best = e.line
            bestT = e.t
        }
        return best
    }
}
