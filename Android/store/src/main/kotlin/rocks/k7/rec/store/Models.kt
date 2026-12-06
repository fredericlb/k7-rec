// Models.kt: the rows of the iOS store, read from the JSON the iPhone sends; a missing field reads as its zero.
// What a reader gets wrong: `path` is relative to the library root, never absolute.
package rocks.k7.rec.store

enum class Coll(val id: String) {
    Songs("Songs"), SongFiles("SongFiles"), Takes("Takes"), Moments("Moments"), Markers("Markers"), Records("Records"), Files("Files"),
}

enum class SongFileKind(val id: String) {
    Lyrics("lyrics"), Chords("chords"), Tabs("tabs"), Sheet("sheet"), Audio("audio");

    companion object {
        fun of(id: String): SongFileKind = entries.firstOrNull { it.id == id } ?: Lyrics
    }
}

/** Every tag in use, once whatever its case (the first spelling met), sorted. */
fun List<Song>.allTags(): List<String> =
    flatMap { it.tags }.distinctBy { it.lowercase() }.sortedBy { it.lowercase() }

/** The songs that carry every tag of `picked`, whatever its case; all of them when none is picked. */
fun List<Song>.tagged(picked: Set<String>): List<Song> {
    val wanted = picked.map { it.lowercase() }
    return filter { song -> val have = song.tags.map { it.lowercase() }.toSet(); wanted.all { it in have } }
}

data class Song(
    val id: String, val uuid: String, val title: String, val artist: String, val tags: List<String>,
    val createdAt: Double, val folder: String, val favorite: Boolean, val capo: Int,
) {
    /** Whether every word of `query` is in the title, the artist or a tag, ignoring case; a blank query matches all. */
    fun matches(query: String): Boolean {
        val words = query.lowercase().split(' ').filter { it.isNotBlank() }
        val haystack = (listOf(title, artist) + tags).joinToString(" ").lowercase()
        return words.all { it in haystack }
    }

    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "uuid" to uuid, "title" to title, "artist" to artist, "tags" to tags, "createdAt" to createdAt,
        "folder" to folder, "favorite" to favorite, "capo" to capo,
    )

    companion object {
        fun from(r: Row) = Song(
            r.string("id"), r.string("uuid"), r.string("title"), r.string("artist"), r.strings("tags"),
            r.double("createdAt"), r.string("folder"), r.bool("favorite"), r.int("capo").coerceIn(0, 12),
        )
    }
}

data class SongFile(
    val id: String, val songId: String, val kind: SongFileKind, val path: String, val name: String,
    val mime: String, val position: Int,
) {
    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "songId" to songId, "kind" to kind.id, "path" to path, "name" to name, "mime" to mime,
        "position" to position,
    )

    companion object {
        fun from(r: Row) = SongFile(
            r.string("id"), r.string("songId"), SongFileKind.of(r.string("kind")), r.string("path"),
            r.string("name"), r.string("mime"), r.int("position"),
        )
    }
}

data class Take(
    val id: String, val songId: String, val title: String, val createdAt: Double, val duration: Double,
    val envelope: List<Float>, val gain: Double, val audioPath: String,
) {
    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "songId" to songId, "title" to title, "createdAt" to createdAt, "duration" to duration,
        "envelope" to envelope.map { it.toDouble() }, "gain" to gain, "audioPath" to audioPath,
    )

    companion object {
        fun from(r: Row) = Take(
            r.string("id"), r.string("songId"), r.string("title"), r.double("createdAt"), r.double("duration"),
            r.floats("envelope"), r.double("gain"), r.string("audioPath"),
        )
    }
}

data class Moment(
    val id: String, val recordingPath: String, val recordedAt: Double, val startSec: Double, val endSec: Double,
    val text: String, val tags: List<String>, val createdAt: Double, val validated: Boolean, val clipPath: String,
    val envelope: List<Float>,
) {
    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "recordingPath" to recordingPath, "recordedAt" to recordedAt, "startSec" to startSec,
        "endSec" to endSec, "text" to text, "tags" to tags, "createdAt" to createdAt, "validated" to validated,
        "clipPath" to clipPath, "envelope" to envelope.map { it.toDouble() },
    )

    companion object {
        fun from(r: Row) = Moment(
            r.string("id"), r.string("recordingPath"), r.double("recordedAt"), r.double("startSec"),
            r.double("endSec"), r.string("text"), r.strings("tags"), r.double("createdAt"), r.bool("validated"),
            r.string("clipPath"), r.floats("envelope"),
        )
    }
}

data class Marker(
    val id: String, val recordingPath: String, val momentId: String, val atSec: Double, val comment: String,
    val createdAt: Double,
) {
    fun toJson(): Map<String, Any?> = mapOf(
        "id" to id, "recordingPath" to recordingPath, "momentId" to momentId, "atSec" to atSec,
        "comment" to comment, "createdAt" to createdAt,
    )

    companion object {
        fun from(r: Row) = Marker(
            r.string("id"), r.string("recordingPath"), r.string("momentId"), r.double("atSec"),
            r.string("comment"), r.double("createdAt"),
        )
    }
}

/** What `song-<id>.json` holds: the row and its file rows. */
data class SongRecord(val song: Song, val files: List<SongFile>) {
    companion object {
        fun decode(text: String): SongRecord {
            val r = Row.parse(text)
            val song = r.row("song") ?: throw JsonException("a song record without a song")
            return SongRecord(Song.from(song), r.rows("files").map(SongFile::from))
        }
    }
}

/** What `take-<id>.json` holds: the row, its moments and its pins. */
data class TakeRecord(val take: Take, val moments: List<Moment>, val markers: List<Marker>) {
    companion object {
        fun decode(text: String): TakeRecord {
            val r = Row.parse(text)
            val take = r.row("take") ?: throw JsonException("a take record without a take")
            return TakeRecord(Take.from(take), r.rows("moments").map(Moment::from), r.rows("markers").map(Marker::from))
        }
    }
}
