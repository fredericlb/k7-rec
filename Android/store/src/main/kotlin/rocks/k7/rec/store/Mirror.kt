// Mirror.kt: the Android copy of the iPhone's library: records applied by hash, removed only at a commit.
// What a reader gets wrong: a record that does not decode changes nothing, and absence deletes only at `commit`.
package rocks.k7.rec.store

import java.security.MessageDigest

object RecordName {
    fun song(id: String) = "song-$id.json"
    fun take(id: String) = "take-$id.json"
    fun isSong(name: String) = name.startsWith("song-") && name.endsWith(".json")
    fun isTake(name: String) = name.startsWith("take-") && name.endsWith(".json")
    fun isRecord(name: String) = isSong(name) || isTake(name)

    /** `song-abc.json` is `abc`. */
    fun id(name: String): String = name.substringAfter('-').removeSuffix(".json")
}

fun sha256Hex(bytes: ByteArray): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }

class Mirror(private val db: DocStore) {
    /** The record names held here with the hash of the bytes they came from. */
    fun manifest(): Map<String, String> = db.all(Coll.Records).toMap()

    /** True when the rows now hold the record; false when it does not decode, with nothing changed. */
    fun apply(name: String, bytes: ByteArray): Boolean {
        if (!RecordName.isRecord(name)) return false
        val hash = sha256Hex(bytes)
        if (db.get(Coll.Records, name) == hash) return true
        val text = String(bytes, Charsets.UTF_8)
        return try {
            if (RecordName.isSong(name)) applySong(name, hash, SongRecord.decode(text))
            else applyTake(name, hash, TakeRecord.decode(text))
            true
        } catch (e: JsonException) {
            false
        }
    }

    private fun applySong(name: String, hash: String, r: SongRecord) = db.transaction {
        for ((id, json) in db.all(Coll.SongFiles)) if (Row.parse(json).string("songId") == r.song.id) db.delete(Coll.SongFiles, id)
        db.put(Coll.Songs, r.song.id, Json.write(r.song.toJson()))
        for (f in r.files) db.put(Coll.SongFiles, f.id, Json.write(f.toJson()))
        db.put(Coll.Records, name, hash)
    }

    private fun applyTake(name: String, hash: String, r: TakeRecord) = db.transaction {
        val path = r.take.audioPath
        if (path.isNotEmpty()) dropRecording(path)
        db.put(Coll.Takes, r.take.id, Json.write(r.take.toJson()))
        for (m in r.moments) db.put(Coll.Moments, m.id, Json.write(m.toJson()))
        for (k in r.markers) db.put(Coll.Markers, k.id, Json.write(k.toJson()))
        db.put(Coll.Records, name, hash)
    }

    private fun dropRecording(path: String) {
        for (coll in listOf(Coll.Moments, Coll.Markers)) {
            for ((id, json) in db.all(coll)) if (Row.parse(json).string("recordingPath") == path) db.delete(coll, id)
        }
    }

    /** What a finished push names it holds: every other record goes. Returns the names removed. */
    fun commit(names: Set<String>): List<String> {
        val gone = manifest().keys.filter { it !in names }
        db.transaction {
            for (name in gone) {
                val id = RecordName.id(name)
                if (RecordName.isSong(name)) removeSong(id) else removeTake(id)
                db.delete(Coll.Records, name)
            }
        }
        return gone
    }

    private fun removeSong(id: String) {
        for ((fid, json) in db.all(Coll.SongFiles)) if (Row.parse(json).string("songId") == id) db.delete(Coll.SongFiles, fid)
        db.delete(Coll.Songs, id)
    }

    private fun removeTake(id: String) {
        val take = db.get(Coll.Takes, id)?.let { Take.from(Row.parse(it)) }
        if (take != null && take.audioPath.isNotEmpty()) dropRecording(take.audioPath)
        db.delete(Coll.Takes, id)
    }

    // MARK: files

    /** A file that arrived whole: its size and the hash it was checked against. */
    data class FileEntry(val size: Long, val hash: String)

    fun recordFile(path: String, entry: FileEntry) {
        db.put(Coll.Files, path, Json.write(mapOf("size" to entry.size, "hash" to entry.hash)))
    }

    /** The files held here as they were received; whether each is still on the disk is the caller's to check. */
    fun fileManifest(): Map<String, FileEntry> =
        db.all(Coll.Files).associate { (path, json) -> Row.parse(json).let { path to FileEntry(it.double("size").toLong(), it.string("hash")) } }

    /** What a finished push names it holds: every other file's entry goes. Returns the paths removed. */
    fun commitFiles(names: Set<String>): List<String> {
        val gone = fileManifest().keys.filter { it !in names }
        db.transaction { for (p in gone) db.delete(Coll.Files, p) }
        return gone
    }

    // MARK: reads

    /** Favourites first, then by title. */
    fun songs(): List<Song> =
        db.all(Coll.Songs).map { Song.from(Row.parse(it.second)) }
            .sortedWith(compareByDescending<Song> { it.favorite }.thenBy { it.title.lowercase() })

    fun song(id: String): Song? = db.get(Coll.Songs, id)?.let { Song.from(Row.parse(it)) }

    fun files(songId: String): List<SongFile> =
        db.all(Coll.SongFiles).map { SongFile.from(Row.parse(it.second)) }.filter { it.songId == songId }.sortedBy { it.position }

    fun takes(songId: String? = null): List<Take> =
        db.all(Coll.Takes).map { Take.from(Row.parse(it.second)) }.filter { songId == null || it.songId == songId }
            .sortedByDescending { it.createdAt }

    fun moments(recordingPath: String): List<Moment> =
        db.all(Coll.Moments).map { Moment.from(Row.parse(it.second)) }.filter { it.recordingPath == recordingPath }.sortedBy { it.startSec }

    fun markers(recordingPath: String): List<Marker> =
        db.all(Coll.Markers).map { Marker.from(Row.parse(it.second)) }.filter { it.recordingPath == recordingPath }.sortedBy { it.atSec }
}
