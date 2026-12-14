// SongPrefs.kt: what the reader sets on this phone alone (transposition); never sent back, never a data edit.
package rocks.k7.rec.android

import android.content.Context

class SongPrefs(context: Context) {
    private val prefs = context.getSharedPreferences("song-prefs", Context.MODE_PRIVATE)

    fun transpose(songId: String): Int = prefs.getInt("transpose.$songId", 0)

    /** Folded into -5...+6, so the shift is half an octave at most. */
    fun setTranspose(songId: String, semitones: Int) {
        prefs.edit().putInt("transpose.$songId", fold(semitones)).apply()
    }

    /** Guitar or piano over the diagrams: the reader's choice, kept for every song. */
    var piano: Boolean
        get() = prefs.getBoolean("piano", false)
        set(v) { prefs.edit().putBoolean("piano", v).apply() }

    /** Whether the column of diagrams stands beside the chords on a wide screen; hidden until asked for. */
    var showDiagrams: Boolean
        get() = prefs.getBoolean("showDiagrams", false)
        set(v) { prefs.edit().putBoolean("showDiagrams", v).apply() }

    companion object {
        fun fold(semitones: Int): Int = ((semitones + 5).mod(12)) - 5
    }
}
