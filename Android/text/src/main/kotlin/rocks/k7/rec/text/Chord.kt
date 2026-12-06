// Chord.kt: chord recognition and transposition, ported from RehearsalText's Chord.swift.
// A chord is a KNOWN vocabulary, not "any letters" (docs/text.md): "Bad" is a word, not a chord.
package rocks.k7.rec.text

data class Chord(val root: String, val suffix: String, val bass: String?) {
    override fun toString(): String = root + suffix + (bass?.let { "/$it" } ?: "")

    companion object {
        private const val NOTE = "[A-G](?:#|b|♯|♭)?"
        private const val QUALITY = "(?:maj|min|aug|dim|sus|add|m|M|Δ|°|ø|\\+|-)"
        private const val EXT = "(?:[0-9]|[#b][0-9]|\\([^)]*\\))"
        // A quality may follow a number too (`A7sus4`, `C7sus2`), so the two alternate.
        private val chordRe = rx("^$NOTE(?:$QUALITY?(?:$EXT|sus|add|maj)*)(?:/$NOTE)?\\z")
        private val noChord = rx("^N\\.?C\\.?\\z", ignoreCase = true)
        private val flatMark = rx("b|♭")

        /** True if `token` looks like a standalone chord symbol (`C#m7`, `G/B`, `N.C.`). */
        fun isChord(token: String): Boolean {
            if (token.isEmpty()) return false
            if (noChord.test(token)) return true
            return chordRe.test(token)
        }

        /** Root, suffix and slash bass of a chord symbol; null for a non-chord. */
        fun parse(symbol: String): Chord? {
            if (!isChord(symbol)) return null
            val slash = symbol.indexOf('/')
            val head = if (slash >= 0) symbol.substring(0, slash) else symbol
            val (root, rest) = splitRoot(head) ?: return null
            return Chord(root, rest, if (slash >= 0) symbol.substring(slash + 1) else null)
        }

        // A root letter with its optional accidental, and what follows it.
        private fun splitRoot(s: String): Pair<String, String>? {
            if (s.isEmpty() || s[0] !in "ABCDEFG") return null
            var rootEnd = 1
            if (rootEnd < s.length && s[rootEnd] in "#b♯♭") rootEnd++
            return s.substring(0, rootEnd) to s.substring(rootEnd)
        }

        private val sharps = listOf("C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B")
        private val flats = listOf("C", "Db", "D", "Eb", "E", "F", "Gb", "G", "Ab", "A", "Bb", "B")
        private val base = mapOf('C' to 0, 'D' to 2, 'E' to 4, 'F' to 5, 'G' to 7, 'A' to 9, 'B' to 11)

        fun noteIndex(note: String): Int? {
            var idx = base[note.firstOrNull()] ?: return null
            when (note.getOrNull(1)) {
                '#', '♯' -> idx += 1
                'b', '♭' -> idx -= 1
            }
            return ((idx % 12) + 12) % 12
        }

        private fun transposeNote(note: String, semitones: Int, preferFlats: Boolean): String {
            val idx = noteIndex(note) ?: return note
            val next = (((idx + semitones) % 12) + 12) % 12
            return (if (preferFlats) flats else sharps)[next]
        }

        /** One chord moved: only the root and any slash bass move, and a non-chord does not. */
        fun transpose(chord: String, semitones: Int, preferFlats: Boolean? = null): String {
            if (semitones == 0 || !isChord(chord)) return chord
            val flat = preferFlats ?: flatMark.test(chord)
            val parts = parse(chord) ?: return chord
            val newRoot = transposeNote(parts.root, semitones, flat) + parts.suffix
            val bass = parts.bass
            if (bass.isNullOrEmpty()) return newRoot
            return newRoot + "/" + transposeNote(bass, semitones, flat)
        }
    }
}

/** Every chord on a line moved, keeping the exact whitespace between tokens (docs/text.md). */
fun transposeLine(line: String, semitones: Int): String {
    if (semitones == 0) return line
    val out = StringBuilder()
    val token = StringBuilder()
    var inSpace = false
    fun flush() {
        out.append(if (inSpace) token.toString() else Chord.transpose(token.toString(), semitones))
        token.clear()
    }
    for (ch in line) {
        if (ch.isWhitespace() != inSpace && token.isNotEmpty()) flush()
        inSpace = ch.isWhitespace()
        token.append(ch)
    }
    flush()
    return out.toString()
}
