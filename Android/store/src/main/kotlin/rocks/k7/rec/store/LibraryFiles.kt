// LibraryFiles.kt: the library's files (texts, sheets, audio) under one root; a path is relative to it, never absolute.
package rocks.k7.rec.store

import java.io.File
import java.security.MessageDigest
import java.text.Normalizer

class LibraryFiles(val root: File) {
    init { root.mkdirs() }

    private val rootPath = root.canonicalPath

    /** The file at a relative path; a path that climbs out of the root names nothing. */
    fun file(path: String): File? {
        val f = File(root, nfc(path)).canonicalFile
        return f.takeIf { it.path.startsWith(rootPath + File.separator) }
    }

    fun read(path: String): String? = file(path)?.takeIf { it.isFile }?.readText()

    fun write(path: String, bytes: ByteArray) {
        val f = file(path) ?: error("path outside the library: $path")
        f.parentFile?.mkdirs()
        f.writeBytes(bytes)
    }

    fun size(path: String): Long? = file(path)?.takeIf { it.isFile }?.length()

    /** The SHA-256 of a file in lower-case hex, read in blocks. */
    fun sha256(path: String): String? {
        val f = file(path)?.takeIf { it.isFile } ?: return null
        return hashOf(f)
    }

    /** Removes a file and the folders it leaves empty; true when something was removed. */
    fun delete(path: String): Boolean {
        val f = file(path)?.takeIf { it.isFile } ?: return false
        val gone = f.delete()
        var dir = f.parentFile
        while (dir != null && dir.canonicalPath != rootPath && dir.list()?.isEmpty() == true) {
            dir.delete()
            dir = dir.parentFile
        }
        return gone
    }

    /** Every file under the root as (relative path, size), `.part` files included; paths use `/`. */
    fun walk(): Map<String, Long> {
        val out = LinkedHashMap<String, Long>()
        root.walkTopDown().filter { it.isFile }.forEach { out[it.relativeTo(root).invariantSeparatorsPath] = it.length() }
        return out
    }

    companion object {
        const val PART = ".part"

        /** Paths are kept precomposed (NFC), as the iPhone's records spell them, whatever its disk holds. */
        fun nfc(path: String): String = Normalizer.normalize(path, Normalizer.Form.NFC)

        fun hashOf(f: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            f.inputStream().use { input ->
                val buf = ByteArray(64 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    md.update(buf, 0, n)
                }
            }
            return md.digest().joinToString("") { "%02x".format(it) }
        }
    }
}
