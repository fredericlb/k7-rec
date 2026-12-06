// TakeText.kt: the words and times a take screen shows; pure, as on the iPhone (docs/app.md, "Moments and markers").
package rocks.k7.rec.text

object TakeText {
    /** `m:ss` for a time in seconds, rounded down; a time that is not finite reads as zero. */
    fun clock(seconds: Double): String {
        val s = if (seconds.isFinite() && seconds > 0) seconds.toInt() else 0
        return "%d:%02d".format(s / 60, s % 60)
    }

    /** A highlight's title, or the one the phone gives an unnamed one. */
    fun highlightTitle(text: String, startSec: Double): String = text.trim().ifEmpty { "Highlight ${clock(startSec)}" }

    /** A marker's note, or "Marker" for an unnamed one. */
    fun markerNote(comment: String): String = comment.trim().ifEmpty { "Marker" }

    /** The envelope reduced to `bars` peaks, each the loudest sample of its share, as the waveform draws it. */
    fun peaks(samples: List<Float>, bars: Int): List<Float> {
        if (samples.isEmpty() || bars <= 0) return emptyList()
        return List(bars) { i ->
            val lo = i * samples.size / bars
            val hi = maxOf(lo + 1, (i + 1) * samples.size / bars)
            samples.subList(lo, minOf(hi, samples.size)).maxOrNull() ?: 0f
        }
    }
}
