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

class LibraryModel(private val context: Context, db: DocStore = SqliteDocStore(context)) {
    val mirror = Mirror(db)
    val files = LibraryFiles(java.io.File(context.filesDir, "library"))
    val prefs = SongPrefs(context)
    /** Guitar or piano; on the piano a capo moves the chords instead of being named (docs/app.md). */
    var piano by mutableStateOf(prefs.piano)
        private set
    var showDiagrams by mutableStateOf(prefs.showDiagrams)
        private set
    fun toggleDiagrams() { showDiagrams = !showDiagrams; prefs.showDiagrams = showDiagrams }

    fun choosePiano(on: Boolean) { piano = on; prefs.piano = on }

    /** The guitar fingerings of the chords-db data, read once from the assets. */
    val diagrams: rocks.k7.rec.text.ChordDiagrams by lazy {
        val text = runCatching { context.assets.open("chordsdb/guitar.json").bufferedReader().readText() }.getOrNull()
        rocks.k7.rec.text.ChordDiagrams.from(text?.let { runCatching { rocks.k7.rec.store.Json.parse(it) }.getOrNull() })
    }

    var songs by mutableStateOf(mirror.songs())
        private set

    fun reload() { songs = mirror.songs() }

    /** A song file's path in a row is relative to the songs folder, which the library keeps under `Songs/`. */
    fun songFile(path: String): java.io.File? = files.file("Songs/$path")

    /** A take's `audioPath` is a file name in the takes folder. */
    fun takeFile(audioPath: String): java.io.File? = files.file("Takes/$audioPath")

    /** The song's folder under the songs folder, as the record names it or its files do. */
    fun folderOf(song: Song): String = song.folder.ifEmpty { mirror.files(song.id).firstOrNull()?.path?.substringBefore('/') ?: "" }

    /** The audio the song can play: its master, its instrumental, its four stems; each only when its files are here. */
    fun audioFor(song: Song, semitones: Int): rocks.k7.rec.android.audio.SongAudio {
        val folder = folderOf(song)
        fun present(path: String) = songFile(path)?.takeIf { it.isFile }
        val master = mirror.files(song.id).firstOrNull { it.kind == SongFileKind.Audio }?.let { present(it.path) }
        val instrumental = if (folder.isEmpty()) null else present(rocks.k7.rec.text.Stem.instrumentalPath(folder))
        val stems = if (folder.isEmpty()) null else rocks.k7.rec.text.Stem.entries.associateWith { present(rocks.k7.rec.text.Stem.path(folder, it)) }
            .takeIf { m -> m.values.all { it != null } }?.mapValues { it.value!! }
        return rocks.k7.rec.android.audio.SongAudio(master, instrumental, stems, semitones)
    }

    /** The song's sheets in the record's order. */
    fun sheets(songId: String) = mirror.files(songId).filter { it.kind == SongFileKind.Sheet }

    fun texts(songId: String): SongTexts {
        val byKind = mirror.files(songId).groupBy { it.kind }
        fun text(kind: SongFileKind) = byKind[kind]?.firstNotNullOfOrNull { songFile(it.path)?.takeIf { f -> f.isFile }?.readText() } ?: ""
        return SongTexts(text(SongFileKind.Chords), text(SongFileKind.Lyrics), text(SongFileKind.Tabs))
    }
}
