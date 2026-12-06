// The service over a real loopback socket: what iOS will send, with java.net as the client.
package rocks.k7.rec.sync

import rocks.k7.rec.store.Json
import rocks.k7.rec.store.LibraryFiles
import rocks.k7.rec.store.MemoryDocStore
import rocks.k7.rec.store.Mirror
import rocks.k7.rec.store.sha256Hex
import java.io.File
import java.net.HttpURLConnection
import java.net.InetAddress
import java.net.ServerSocket
import java.net.URL
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SyncServiceTest {
    private val root = Files.createTempDirectory("lib").toFile()
    private val files = LibraryFiles(root)
    private val mirror = Mirror(MemoryDocStore())
    private val fingerprint = ByteArray(32) { it.toByte() }
    private val pairing = Pairing(fingerprint, MemoryTokenStore())
    private var changes = 0
    private val progress = mutableListOf<Triple<String, Long, Long>>()
    private val service = SyncService(mirror, files, pairing, { changes++ }) { p, held, total -> synchronized(progress) { progress += Triple(p, held, total) } }
    private val server = HttpServer(ServerSocket(0, 10, InetAddress.getLoopbackAddress()), service::handle).also { it.start() }
    private var token: String? = null

    @AfterTest fun stop() { server.stop(); root.deleteRecursively() }

    private class Reply(val status: Int, val body: ByteArray, val headers: Map<String, String>) {
        val text get() = String(body)
        fun json() = Json.parse(text) as Map<*, *>
    }

    private fun call(method: String, path: String, body: ByteArray? = null, headers: Map<String, String> = emptyMap(), auth: Boolean = true): Reply {
        val c = URL("http://127.0.0.1:${server.port}$path").openConnection() as HttpURLConnection
        c.requestMethod = method
        if (auth) token?.let { c.setRequestProperty("Authorization", "Bearer $it") }
        for ((k, v) in headers) c.setRequestProperty(k, v)
        if (body != null) {
            c.doOutput = true
            c.setFixedLengthStreamingMode(body.size)
            c.outputStream.use { it.write(body) }
        }
        val status = c.responseCode
        val bytes = (if (status >= 400) c.errorStream else c.inputStream)?.readBytes() ?: ByteArray(0)
        return Reply(status, bytes, c.headerFields.filterKeys { it != null }.mapValues { it.value.first() })
    }

    private fun pair() {
        val code = pairing.newCode()
        val r = call("POST", "/pair", Json.write(mapOf("proof" to Pairing.proof(code, fingerprint))).toByteArray(), auth = false)
        assertEquals(200, r.status)
        token = r.json()["token"] as String
    }

    private fun put(path: String, data: ByteArray, extra: Map<String, String> = emptyMap(), hash: String = sha256Hex(data)) =
        call("PUT", "/files/$path", data, mapOf("X-Sha256" to hash) + extra)

    private val song = """{"song":{"id":"s1","title":"Sinnerman"},"files":[]}""".toByteArray()

    @Test fun everythingNeedsAToken() {
        assertEquals(401, call("GET", "/manifest").status)
        assertEquals(401, call("PUT", "/records/song-s1.json", song).status)
        assertEquals(401, call("POST", "/pair", "{\"proof\":\"00\"}".toByteArray(), auth = false).status)
    }

    @Test fun aRecordIsAppliedAndListedWithItsHash() {
        pair()
        assertEquals(204, call("PUT", "/records/song-s1.json", song).status)
        assertEquals("Sinnerman", mirror.song("s1")?.title)
        assertEquals(1, changes)
        val manifest = call("GET", "/manifest").json()
        assertEquals(mapOf("song-s1.json" to sha256Hex(song)), manifest["records"])
    }

    @Test fun aRecordThatDoesNotDecodeIsRefusedAndAnUnknownNameIsABadRequest() {
        pair()
        assertEquals(422, call("PUT", "/records/song-s1.json", "{\"song\":".toByteArray()).status)
        assertEquals(400, call("PUT", "/records/notes.txt", song).status)
        assertTrue(mirror.songs().isEmpty())
    }

    @Test fun aFileLandsOnlyWhenItsHashMatches() {
        pair()
        val data = "Am G F".toByteArray()
        assertEquals(409, put("Songs/a/chords.txt", data, hash = "0".repeat(64)).status)
        assertFalse(File(root, "Songs/a/chords.txt").exists())
        assertFalse(File(root, "Songs/a/chords.txt.part").exists(), "a wrong body leaves no part")
        assertEquals(204, put("Songs/a/chords.txt", data).status)
        assertEquals("Am G F", files.read("Songs/a/chords.txt"))
        val listed = (call("GET", "/manifest").json()["files"] as Map<*, *>)["Songs/a/chords.txt"] as Map<*, *>
        assertEquals(sha256Hex(data), listed["hash"])
        assertEquals(data.size.toLong(), (listed["size"] as Number).toLong())
    }

    @Test fun aLargeFileReportsItsProgressUpToTheWholeSize() {
        pair()
        val data = ByteArray(1_000_000) { (it % 251).toByte() }
        assertEquals(204, put("Takes/big.m4a", data).status)
        val seen = synchronized(progress) { progress.toList() }
        assertTrue(seen.size >= 3, "a megabyte is reported in steps, not once")
        assertEquals(Triple("Takes/big.m4a", 1_000_000L, 1_000_000L), seen.last())
        assertTrue(seen.map { it.second }.zipWithNext().all { (a, b) -> a < b })
    }

    @Test fun namesWithSpacesAndAccentsAreDecoded() {
        pair()
        assertEquals(204, put("Songs/Où sont-ils/lyrics.txt".replace(" ", "%20").replace("Où", "O%C3%B9"), "x".toByteArray()).status)
        assertEquals("x", files.read("Songs/Où sont-ils/lyrics.txt"))
    }

    @Test fun aDecomposedPathIsKeptAsItsPrecomposedSpelling() {
        pair()
        assertEquals(204, put("Songs/Ou%CC%80 sont/a.txt".replace(" ", "%20"), "x".toByteArray()).status)
        assertEquals("x", files.read("Songs/O\u00f9 sont/a.txt"))
        assertEquals("x", files.read("Songs/Ou\u0300 sont/a.txt"), "a reader may spell it either way")
        assertEquals(listOf("Songs/O\u00f9 sont/a.txt"), files.walk().keys.toList())
    }

    @Test fun pathsOutsideSongsAndTakesAreRefused() {
        pair()
        for (bad in listOf("Records/x.json", "Songs/../x", "Songs//x", "Songs", "Models/m.bin", "Songs/a%5Cb", "Songs/a/b.part")) {
            assertEquals(400, put(bad, "x".toByteArray()).status, bad)
        }
        assertTrue(files.walk().isEmpty())
    }

    @Test fun aCutTransferIsListedAsPartialAndResumedFromItsSize() {
        pair()
        val data = ByteArray(10_000) { (it % 251).toByte() }
        // The first 4000 bytes arrive, then the connection dies: the body is shorter than it announced.
        val raw = java.net.Socket("127.0.0.1", server.port)
        raw.getOutputStream().apply {
            write(("PUT /files/Takes/t.m4a HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer $token\r\nX-Sha256: ${sha256Hex(data)}\r\nContent-Length: ${data.size}\r\n\r\n").toByteArray())
            write(data, 0, 4000)
            flush()
        }
        raw.close()
        repeat(50) { if ((call("GET", "/manifest").json()["partial"] as Map<*, *>).isEmpty()) Thread.sleep(20) }
        val partial = call("GET", "/manifest").json()["partial"] as Map<*, *>
        assertEquals(4000L, (partial["Takes/t.m4a"] as Number).toLong())
        assertFalse((call("GET", "/manifest").json()["files"] as Map<*, *>).containsKey("Takes/t.m4a"))
        val wrong = put("Takes/t.m4a", data.copyOfRange(3000, 10_000), mapOf("Content-Range" to "bytes 3000-9999/10000"), hash = sha256Hex(data))
        assertEquals(416, wrong.status)
        assertEquals("4000", wrong.headers.entries.first { it.key.equals("X-Partial-Size", true) }.value)
        assertEquals(204, put("Takes/t.m4a", data.copyOfRange(4000, 10_000), mapOf("Content-Range" to "bytes 4000-9999/10000"), hash = sha256Hex(data)).status)
        assertEquals(sha256Hex(data), files.sha256("Takes/t.m4a"))
        assertFalse(File(root, "Takes/t.m4a.part").exists())
    }

    @Test fun aCommitRemovesWhatItDoesNotNameAndNothingBefore() {
        pair()
        call("PUT", "/records/song-s1.json", song)
        call("PUT", "/records/song-s2.json", song.decodeToString().replace("s1", "s2").toByteArray())
        put("Songs/a/chords.txt", "a".toByteArray())
        put("Songs/b/chords.txt", "b".toByteArray())
        assertEquals(2, mirror.songs().size)
        assertTrue(File(root, "Songs/b/chords.txt").exists(), "a push that has not committed deletes nothing")
        val commit = call("POST", "/commit", Json.write(mapOf("records" to listOf("song-s1.json"), "files" to listOf("Songs/a/chords.txt"))).toByteArray())
        assertEquals(200, commit.status)
        assertEquals(listOf("song-s2.json"), commit.json()["removedRecords"])
        assertEquals(1L, (commit.json()["removedFiles"] as Number).toLong())
        assertEquals(listOf("s1"), mirror.songs().map { it.id })
        assertNull(files.read("Songs/b/chords.txt"))
        assertFalse(File(root, "Songs/b").exists(), "the empty folder goes with its file")
        assertNotNull(files.read("Songs/a/chords.txt"))
    }

    @Test fun aKeptConnectionServesSeveralRequests() {
        pair()
        repeat(3) { assertEquals(200, call("GET", "/manifest").status) }
        assertEquals(404, call("GET", "/nothing").status)
    }

    @Test fun aBodyOfChunkedEncodingIsNotAccepted() {
        val raw = java.net.Socket("127.0.0.1", server.port)
        raw.getOutputStream().write("PUT /records/x HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n0\r\n\r\n".toByteArray())
        assertTrue(raw.getInputStream().bufferedReader().readLine().contains("501"))
        raw.close()
    }
}
