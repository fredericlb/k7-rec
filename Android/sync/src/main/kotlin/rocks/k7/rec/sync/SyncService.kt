// SyncService.kt: the receiving side of docs/push.md as an HttpHandler over the mirror and the library's files.
// What a reader gets wrong: nothing is deleted before `/commit`, and a file moves into place only once its hash matches.
package rocks.k7.rec.sync

import rocks.k7.rec.store.Json
import rocks.k7.rec.store.LibraryFiles
import rocks.k7.rec.store.Mirror
import rocks.k7.rec.store.RecordName
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.security.MessageDigest

class SyncService(
    private val mirror: Mirror,
    private val files: LibraryFiles,
    private val pairing: Pairing,
    /** Called after a record or a commit changed the rows, from a server thread. */
    private val onChange: () -> Unit = {},
    /** Called as a file's body arrives: the path, the bytes of the whole file held so far, and its size; from a server thread. */
    private val onProgress: (path: String, held: Long, total: Long) -> Unit = { _, _, _ -> },
) {
    private val lock = Any()

    companion object {
        const val MAX_RECORD = 32L * 1024 * 1024
        const val MAX_JSON = 8L * 1024 * 1024
        private const val PROGRESS_STEP = 256L * 1024

        /** A library path a push may name: under Songs/ or Takes/, no `..`, no empty part, no backslash or NUL. */
        fun validPath(path: String): Boolean {
            if (path.isEmpty() || '\\' in path || '\u0000' in path || path.endsWith(LibraryFiles.PART)) return false
            val parts = path.split('/')
            return parts.size >= 2 && parts[0] in setOf("Songs", "Takes") && parts.none { it.isEmpty() || it == "." || it == ".." }
        }
    }

    fun handle(r: HttpRequest): HttpResponse {
        if (r.method == "POST" && r.path == "/pair") return pair(r)
        if (!pairing.isAuthorized(r.bearer())) return HttpResponse(401)
        return when {
            r.method == "GET" && r.path == "/manifest" -> manifest()
            r.method == "PUT" && r.path.startsWith("/records/") -> putRecord(r, r.path.removePrefix("/records/"))
            r.method == "PUT" && r.path.startsWith("/files/") -> putFile(r, LibraryFiles.nfc(r.path.removePrefix("/files/")))
            r.method == "POST" && r.path == "/commit" -> commit(r)
            else -> HttpResponse(404)
        }
    }

    private fun pair(r: HttpRequest): HttpResponse {
        val proof = (runCatching { Json.parse(String(r.readBody(MAX_JSON))) }.getOrNull() as? Map<*, *>)?.get("proof") as? String
        val token = proof?.let { pairing.pair(it) } ?: return HttpResponse(401)
        return HttpResponse.json(200, Json.write(mapOf("token" to token)))
    }

    private fun manifest(): HttpResponse {
        val onDisk = files.walk()
        val whole = mirror.fileManifest().filter { (path, e) -> onDisk[path] == e.size }
        val partial = onDisk.filterKeys { it.endsWith(LibraryFiles.PART) }.mapKeys { it.key.removeSuffix(LibraryFiles.PART) }
        val out = mapOf(
            "records" to synchronized(lock) { mirror.manifest() },
            "files" to whole.mapValues { mapOf("size" to it.value.size, "hash" to it.value.hash) },
            "partial" to partial,
        )
        return HttpResponse.json(200, Json.write(out))
    }

    private fun putRecord(r: HttpRequest, name: String): HttpResponse {
        if (!RecordName.isRecord(name) || '/' in name) return HttpResponse(400)
        val bytes = r.readBody(MAX_RECORD)
        val ok = synchronized(lock) { mirror.apply(name, bytes) }
        if (ok) onChange()
        return HttpResponse(if (ok) 204 else 422)
    }

    private fun putFile(r: HttpRequest, path: String): HttpResponse {
        if (!validPath(path)) return HttpResponse(400)
        val expected = r.header("x-sha256")?.lowercase()?.takeIf { it.length == 64 } ?: return HttpResponse(400)
        val part = files.file(path + LibraryFiles.PART) ?: return HttpResponse(400)
        part.parentFile?.mkdirs()
        val range = r.header("content-range")?.let { parseRange(it) }
        val start = range?.first ?: 0L
        if (start != (if (part.isFile) part.length() else 0L) && !(start == 0L && range == null)) {
            return HttpResponse(416, headers = mapOf("X-Partial-Size" to (if (part.isFile) part.length() else 0L).toString()))
        }
        FileOutputStream(part, start > 0).use { out ->
            val buf = ByteArray(64 * 1024)
            var left = r.contentLength
            val total = start + r.contentLength
            var reported = 0L
            while (left > 0) {
                val n = r.body.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                if (n < 0) throw IOException("the body ended early")
                out.write(buf, 0, n)
                left -= n
                val held = total - left
                if (held - reported >= PROGRESS_STEP || left == 0L) { reported = held; onProgress(path, held, total) }
            }
        }
        if (range != null && part.length() != range.third) return HttpResponse(204)
        if (LibraryFiles.hashOf(part) != expected) {
            part.delete()
            return HttpResponse(409)
        }
        val target = files.file(path) ?: return HttpResponse(400)
        if (target.exists()) target.delete()
        if (!part.renameTo(target)) return HttpResponse(500)
        synchronized(lock) { mirror.recordFile(path, Mirror.FileEntry(target.length(), expected)) }
        return HttpResponse(204)
    }

    /** `bytes from-last/total` as (from, last, total); null when it is not that. */
    private fun parseRange(h: String): Triple<Long, Long, Long>? {
        val m = Regex("""^bytes (\d+)-(\d+)/(\d+)$""").find(h.trim()) ?: return null
        val (a, b, c) = m.destructured
        return Triple(a.toLong(), b.toLong(), c.toLong())
    }

    private fun commit(r: HttpRequest): HttpResponse {
        val body = Json.parse(String(r.readBody(MAX_JSON))) as? Map<*, *> ?: return HttpResponse(400)
        val records = (body["records"] as? List<*>)?.filterIsInstance<String>()?.toSet() ?: return HttpResponse(400)
        val paths = (body["files"] as? List<*>)?.filterIsInstance<String>()?.map(LibraryFiles::nfc)?.toSet() ?: return HttpResponse(400)
        val removedRecords = synchronized(lock) { mirror.commit(records) }
        val removedPaths = synchronized(lock) { mirror.commitFiles(paths) }
        val removed = removedPaths.count { files.delete(it) }
        onChange()
        return HttpResponse.json(200, Json.write(mapOf("removedRecords" to removedRecords.sorted(), "removedFiles" to removed)))
    }
}
