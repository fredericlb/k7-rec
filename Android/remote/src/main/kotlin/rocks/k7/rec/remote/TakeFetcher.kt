// TakeFetcher.kt: a take a K7 holds, brought into the phone's library: its audio first (resumed from a part that a cut
// left, checked against the digest of the whole file), then its record, so a take shows only once its sound is here.
// What a reader gets wrong: a file moves into place only when its hash is the K7's, and a record that is not a take's is refused.
package rocks.k7.rec.remote

import rocks.k7.rec.store.JsonException
import rocks.k7.rec.store.LibraryFiles
import rocks.k7.rec.store.Mirror
import rocks.k7.rec.store.TakeRecord
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

class TakeFetcher(private val client: RemoteClient, private val files: LibraryFiles, private val mirror: Mirror) {
    /** Fetches take `id`; `progress` is told the bytes of the audio held and its whole size. Returns the take's title. */
    fun fetch(id: String, progress: (held: Long, total: Long) -> Unit = { _, _ -> }): String {
        val record = client.takeRecord(id)
        val parsed = try { TakeRecord.decode(String(record)) } catch (e: JsonException) { throw RemoteException(0, "bad_record", "The K7 sent a record this phone cannot read.") }
        val name = LibraryFiles.nfc(parsed.take.audioPath)
        if (parsed.take.id != id) throw RemoteException(0, "bad_record", "The K7 sent another take than the one asked for.")
        if (name.isNotEmpty()) {
            if (!safeName(name)) throw RemoteException(0, "bad_record", "The take names a file outside the takes folder.")
            val path = "Takes/$name"
            val have = mirror.fileManifest()[path]
            if (have == null || files.size(path) != have.size) downloadAudio(id, path, progress)
        }
        if (!mirror.apply("take-$id.json", record)) throw RemoteException(0, "bad_record", "The record of the take could not be kept.")
        return parsed.take.title
    }

    private fun safeName(name: String) = '/' !in name && '\\' !in name && name != "." && name != ".." && '\u0000' !in name

    private fun downloadAudio(id: String, path: String, progress: (Long, Long) -> Unit) {
        val part = files.file(path + LibraryFiles.PART) ?: throw RemoteException(0, "bad_record", "The take names a file outside the library.")
        part.parentFile?.mkdirs()
        for (attempt in 0..1) {
            val from = if (attempt == 0 && part.isFile) part.length() else 0L
            if (from == 0L) part.delete()
            val got = try { client.downloadAudio(id, from) } catch (e: RemoteException) {
                // A part longer than the file the K7 now holds starts again from nothing.
                if (e.code == "range" && from > 0) continue
                throw e
            }
            got.input.use { input ->
                val expected = got.headers["x-sha256"] ?: throw RemoteException(0, "bad_file", "The K7 sent no digest for the file.")
                val total = got.headers["x-file-size"]?.toLongOrNull() ?: (from + (got.headers["content-length"]?.toLongOrNull() ?: 0L))
                // A K7 that ignored the range sends the whole file: the part is written over.
                val resuming = from > 0 && got.status == 206
                FileOutputStream(part, resuming).use { out ->
                    var held = if (resuming) from else 0L
                    val buf = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        held += n
                        progress(held, total)
                    }
                }
                if (part.length() == total && LibraryFiles.hashOf(part) == expected) {
                    val target = files.file(path) ?: throw RemoteException(0, "bad_record", "The take names a file outside the library.")
                    if (target.exists()) target.delete()
                    if (!part.renameTo(target)) throw IOException("The file could not be put in place.")
                    mirror.recordFile(path, Mirror.FileEntry(target.length(), expected))
                    return
                }
            }
            // What arrived is not the K7's file: a resumed part may have been of another file, so once more from the start.
            part.delete()
        }
        throw RemoteException(0, "bad_file", "The file did not arrive intact. Try again.")
    }
}
