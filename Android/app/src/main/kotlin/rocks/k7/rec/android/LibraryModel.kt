// LibraryModel.kt: the app's one source of truth, the mirror over SQLite and the files beside it.
package rocks.k7.rec.android

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import rocks.k7.rec.store.DocStore
import rocks.k7.rec.store.Mirror
import rocks.k7.rec.store.Song
import rocks.k7.rec.store.LibraryFiles
import rocks.k7.rec.store.SongFileKind

/** The texts a song carries, read from its files; a missing file reads as empty. */
data class SongTexts(val chords: String, val lyrics: String, val tabs: String) {
    val hasChords get() = chords.isNotBlank()
    val hasLyrics get() = lyrics.isNotBlank()
    val hasTabs get() = tabs.isNotBlank()
}

class LibraryModel(context: Context, db: DocStore = SqliteDocStore(context)) {
    val mirror = Mirror(db)
    val files = LibraryFiles(java.io.File(context.filesDir, "library"))
    val prefs = SongPrefs(context)
    var songs by mutableStateOf(mirror.songs())
        private set

    fun reload() { songs = mirror.songs() }

    /** The song's sheets in the record's order. */
    fun sheets(songId: String) = mirror.files(songId).filter { it.kind == SongFileKind.Sheet }

    fun texts(songId: String): SongTexts {
        val byKind = mirror.files(songId).groupBy { it.kind }
        fun text(kind: SongFileKind) = byKind[kind]?.firstNotNullOfOrNull { files.read(it.path) } ?: ""
        return SongTexts(text(SongFileKind.Chords), text(SongFileKind.Lyrics), text(SongFileKind.Tabs))
    }
}
