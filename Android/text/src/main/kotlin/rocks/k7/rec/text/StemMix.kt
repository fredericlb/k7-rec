// StemMix.kt: the four stems, how loud each plays (level, mute, solo) and the sum of their samples; pure.
// What a reader gets wrong: a solo silences every other stem and wins over a mute; the sum is clamped, never wrapped.
package rocks.k7.rec.text

/** The four parts a song is split into; the case order is the separation model's output order. */
enum class Stem(val id: String) {
    Drums("drums"), Bass("bass"), Other("other"), Vocals("vocals");

    val title: String get() = id.replaceFirstChar { it.uppercase() }
    val fileName: String get() = "$id.m4a"

    companion object {
        const val FOLDER = "stems"
        const val INSTRUMENTAL = "instrumental.m4a"

        /** The path of a stem file under a song's folder (a path relative to the songs folder). */
        fun path(songFolder: String, stem: Stem): String = "$songFolder/$FOLDER/${stem.fileName}"
        fun instrumentalPath(songFolder: String): String = "$songFolder/$FOLDER/$INSTRUMENTAL"
    }
}

/** How loud each stem plays: a level, a mute, a solo. */
data class StemMix(
    val levels: Map<Stem, Float> = emptyMap(),
    val muted: Set<Stem> = emptySet(),
    val solo: Set<Stem> = emptySet(),
) {
    fun level(stem: Stem): Float = levels[stem] ?: 1f

    /** The gain a stem gets: its level, or 0 when it is muted or another one is solo. */
    fun gain(stem: Stem): Float = when {
        solo.isNotEmpty() -> if (stem in solo) level(stem) else 0f
        stem in muted -> 0f
        else -> level(stem)
    }

    fun withLevel(stem: Stem, value: Float) = copy(levels = levels + (stem to value.coerceIn(0f, 1f)))
    fun toggleMute(stem: Stem) = copy(muted = if (stem in muted) muted - stem else muted + stem)
    fun toggleSolo(stem: Stem) = copy(solo = if (stem in solo) solo - stem else solo + stem)

    companion object {
        /**
         * The weighted sum of `inputs` (16-bit samples, one array per stem, `count` valid samples each) into `out`,
         * each sample clamped to the 16-bit range. A stem with gain 0 is skipped.
         */
        fun sum(inputs: List<ShortArray>, gains: FloatArray, out: ShortArray, count: Int) {
            for (i in 0 until count) {
                var acc = 0f
                for (k in inputs.indices) {
                    val g = gains[k]
                    if (g != 0f && i < inputs[k].size) acc += inputs[k][i] * g
                }
                out[i] = acc.coerceIn(-32768f, 32767f).toInt().toShort()
            }
        }
    }
}
