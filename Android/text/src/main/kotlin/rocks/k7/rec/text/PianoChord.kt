// PianoChord.kt: a chord symbol as keys to press, in root position with the right hand's usual fingering.
// A slash chord's bass is the left hand's, an octave below; an unknown quality falls back to its triad.
package rocks.k7.rec.text

/** The keys of one chord, counted in semitones from a C; a view draws only the stretch they need. */
data class PianoVoicing(val keys: List<Int>, val fingers: List<Int>, val bass: Int?)

object PianoChord {
    /** The letter of a white key, null for a black one; keys count in semitones from a C. */
    fun whiteName(key: Int): String? = mapOf(0 to "C", 2 to "D", 4 to "E", 5 to "F", 7 to "G", 9 to "A", 11 to "B")[key.mod(12)]

    // Semitones above the root; the longest chords drop a tone so the hand holds five keys at most.
    private val intervals: Map<String, List<Int>> = mapOf(
        "" to listOf(0, 4, 7), "m" to listOf(0, 3, 7), "dim" to listOf(0, 3, 6), "dim7" to listOf(0, 3, 6, 9),
        "aug" to listOf(0, 4, 8), "sus2" to listOf(0, 2, 7), "sus4" to listOf(0, 5, 7), "5" to listOf(0, 7),
        "6" to listOf(0, 4, 7, 9), "m6" to listOf(0, 3, 7, 9), "69" to listOf(0, 4, 7, 9, 14),
        "7" to listOf(0, 4, 7, 10), "7sus4" to listOf(0, 5, 7, 10), "maj7" to listOf(0, 4, 7, 11),
        "m7" to listOf(0, 3, 7, 10), "m7b5" to listOf(0, 3, 6, 10), "mmaj7" to listOf(0, 3, 7, 11),
        "7b5" to listOf(0, 4, 6, 10), "7#5" to listOf(0, 4, 8, 10), "7b9" to listOf(0, 4, 7, 10, 13),
        "7#9" to listOf(0, 4, 7, 10, 15), "9" to listOf(0, 4, 7, 10, 14), "maj9" to listOf(0, 4, 7, 11, 14),
        "m9" to listOf(0, 3, 7, 10, 14), "add9" to listOf(0, 4, 7, 14), "madd9" to listOf(0, 3, 7, 14),
        "11" to listOf(0, 7, 10, 14, 17), "m11" to listOf(0, 3, 10, 14, 17), "13" to listOf(0, 4, 10, 14, 21),
        "m13" to listOf(0, 3, 10, 14, 21), "maj13" to listOf(0, 4, 11, 14, 21),
    )

    private val aliases: Map<String, String> = mapOf(
        "maj" to "", "M" to "", "min" to "m", "-" to "m", "°" to "dim", "°7" to "dim7", "+" to "aug", "sus" to "sus4",
        "2" to "sus2", "M7" to "maj7", "Δ" to "maj7", "Δ7" to "maj7", "ø" to "m7b5", "ø7" to "m7b5", "min7" to "m7",
        "-7" to "m7", "aug7" to "7#5", "+7" to "7#5", "m(maj7)" to "mmaj7", "mM7" to "mmaj7", "add2" to "add9",
        "7(b9)" to "7b9", "7(#9)" to "7#9",
    )

    private fun fingers(n: Int): List<Int> = when (n) {
        1 -> listOf(1)
        2 -> listOf(1, 5)
        3 -> listOf(1, 3, 5)
        4 -> listOf(1, 2, 3, 5)
        else -> (1..minOf(n, 5)).toList()
    }

    /** The keys of `symbol`, null for what is not a chord. */
    fun voicing(symbol: String): PianoVoicing? {
        val chord = Chord.parse(symbol) ?: return null
        val root = Chord.noteIndex(chord.root) ?: return null
        val suffix = chord.suffix.replace("♯", "#").replace("♭", "b")
        val wanted = aliases[suffix] ?: suffix
        val minor = wanted.startsWith("m") && !wanted.startsWith("maj")
        val steps = intervals[wanted] ?: intervals.getValue(if (minor) "m" else "")
        val bass = chord.bass?.let { Chord.noteIndex(it) }
        // With a bass, the right hand moves up an octave so the left has the lowest one to itself.
        val start = root + if (bass == null) 0 else 12
        val keys = steps.map { start + it }
        return PianoVoicing(keys, fingers(keys.size), bass)
    }
}
