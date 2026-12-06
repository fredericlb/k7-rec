// ChordDiagrams.kt: guitar fingerings from the chords-db data (App/Resources/ChordsDB/guitar.json), as the web's chordDiagram.ts.
// What a reader gets wrong: the lookup answers null for what is not a chord; it never invents a fingering.
package rocks.k7.rec.text

/** One guitar fingering; `frets` are relative to `baseFret` when that is above 1, -1 mutes a string. */
data class ChordFingering(val frets: List<Int>, val fingers: List<Int>, val baseFret: Int, val barres: List<Int>, val capo: Boolean)

class ChordDiagrams private constructor(private val db: Map<String, List<Entry>>) {
    private class Entry(val suffix: String, val first: ChordFingering)

    companion object {
        /** From the parsed JSON of guitar.json (maps, lists, strings and numbers); anything unreadable is left out. */
        fun from(parsed: Any?): ChordDiagrams {
            val chords = ((parsed as? Map<*, *>)?.get("chords") as? Map<*, *>) ?: return ChordDiagrams(emptyMap())
            val out = HashMap<String, List<Entry>>()
            for ((key, list) in chords) {
                out[key as String] = (list as? List<*>)?.mapNotNull { e ->
                    val entry = e as? Map<*, *> ?: return@mapNotNull null
                    val position = (entry["positions"] as? List<*>)?.firstOrNull() as? Map<*, *> ?: return@mapNotNull null
                    fun ints(k: String) = (position[k] as? List<*>)?.mapNotNull { (it as? Number)?.toInt() } ?: emptyList()
                    Entry(
                        entry["suffix"] as? String ?: return@mapNotNull null,
                        ChordFingering(ints("frets"), ints("fingers"), (position["baseFret"] as? Number)?.toInt() ?: 1, ints("barres"), position["capo"] as? Boolean ?: false),
                    )
                } ?: emptyList()
            }
            return ChordDiagrams(out)
        }

        // Root note to the database's key: sharps spelled out, enharmonics folded.
        private val rootToDb = mapOf(
            "C" to "C", "C#" to "Csharp", "Db" to "Csharp", "B#" to "C", "D" to "D", "D#" to "Eb", "Eb" to "Eb", "E" to "E", "Fb" to "E",
            "F" to "F", "E#" to "F", "F#" to "Fsharp", "Gb" to "Fsharp", "G" to "G", "G#" to "Ab", "Ab" to "Ab", "A" to "A", "A#" to "Bb",
            "Bb" to "Bb", "B" to "B", "Cb" to "B",
        )

        private val suffixAliases = mapOf(
            "" to "major", "maj" to "major", "M" to "major", "m" to "minor", "min" to "minor", "-" to "minor", "dim" to "dim", "dim7" to "dim7",
            "°" to "dim", "°7" to "dim7", "aug" to "aug", "+" to "aug", "sus" to "sus4", "sus2" to "sus2", "sus4" to "sus4", "6" to "6",
            "m6" to "m6", "69" to "69", "7" to "7", "7sus4" to "7sus4", "maj7" to "maj7", "M7" to "maj7", "m7" to "m7", "m7b5" to "m7b5",
            "ø" to "m7b5", "9" to "9", "maj9" to "maj9", "m9" to "m9", "add9" to "add9", "madd9" to "madd9", "11" to "11", "m11" to "m11",
            "13" to "13", "m13" to "m13", "maj13" to "maj13", "7b5" to "7b5", "7b9" to "7b9", "7#9" to "7#9", "mmaj7" to "mmaj7",
        )

        private fun norm(s: String) = s.replace("♯", "#").replace("♭", "b")
    }

    /** The first fingering for `symbol`: exact quality, then the slash form, then the bare triad; null when unknown. */
    fun fingering(symbol: String): ChordFingering? {
        val chord = Chord.parse(symbol) ?: return null
        val entries = db[rootToDb[norm(chord.root)] ?: return null] ?: return null
        val suffix = norm(chord.suffix)
        val wanted = suffixAliases[suffix] ?: suffix
        val minor = wanted.startsWith("m") && !wanted.startsWith("maj")
        fun find(s: String) = entries.firstOrNull { it.suffix == s }
        var match: Entry? = null
        chord.bass?.let { match = find((if (minor) "m" else "") + "/" + norm(it)) }
        return (match ?: find(wanted) ?: find(if (minor) "minor" else "major"))?.first
    }
}
