// SongFolderLayout.kt: the names of the files in a song folder; names only, no I/O.
package rocks.k7.rec.text

object SongFolderLayout {
    const val LYRICS = "lyrics.txt"
    const val TABS = "tabs.txt"
    const val CHORDS = "chords.txt"
    const val SHEETS_FOLDER = "sheets"
    const val SIDECAR = "song.yaml"
    /** The master's base name; its extension is the audio format's (`original.flac`). */
    const val MASTER_BASE_NAME = "original"

    /** The texts a song may carry, in the order a reader lists them. */
    val textFiles = listOf(LYRICS, TABS, CHORDS)

    fun sheetPath(name: String): String = "$SHEETS_FOLDER/$name"

    fun isMaster(name: String): Boolean =
        name.startsWith("$MASTER_BASE_NAME.") && name.length > MASTER_BASE_NAME.length + 1

    /** A song is in the songbook when it has a text or a sheet; `entries` are paths relative to the folder. */
    fun carriesSongbook(entries: List<String>): Boolean =
        entries.any { it in textFiles || it.startsWith("$SHEETS_FOLDER/") }
}
