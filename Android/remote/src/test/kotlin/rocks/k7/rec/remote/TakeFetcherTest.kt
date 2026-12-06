package rocks.k7.rec.remote

import rocks.k7.rec.store.LibraryFiles
import rocks.k7.rec.store.MemoryDocStore
import rocks.k7.rec.store.Mirror
import rocks.k7.rec.store.sha256Hex
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.nio.file.Files
import kotlin.test.AfterTest
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A K7 that holds one take: its record and its audio, answering a range as the K7 does. */
private class TakeK7(var record: String, var audio: ByteArray) : RemoteTransport {
    val downloads = mutableListOf<Long>()
    var digest: String? = null
    var ignoreRange = false
    override val seenFingerprints: List<ByteArray> = emptyList()
    override fun request(method: String, path: String, body: String?, token: String?): Reply =
        if (path.startsWith("/remote/takes/") && '/' !in path.removePrefix("/remote/takes/")) Reply(200, record) else Reply(404, """{"error":"not_found","message":"No such take."}""")
    override fun stream(path: String, token: String): InputStream = ByteArrayInputStream(ByteArray(0))
    override fun download(path: String, token: String, from: Long): Download {
        downloads += from
        val whole = digest ?: sha256Hex(audio)
        val start = if (ignoreRange) 0 else from.toInt()
        if (start > audio.size) throw RemoteException(416, "range", "The K7 holds a shorter file.")
        val status = if (start > 0) 206 else 200
        return Download(status, mapOf("x-sha256" to whole, "x-file-size" to audio.size.toString()), ByteArrayInputStream(audio.copyOfRange(start, audio.size)))
    }
}

class TakeFetcherTest {
    private val root = Files.createTempDirectory("fetch").toFile()
    private val files = LibraryFiles(root)
    private val mirror = Mirror(MemoryDocStore())
    private val audio = ByteArray(300_000) { (it % 251).toByte() }
    private fun record(id: String = "t1", path: String = "take-1.m4a") =
        """{"take":{"id":"$id","songId":"s1","title":"Rehearsal","audioPath":"$path","duration":12},"moments":[{"id":"m1","recordingPath":"$path","startSec":1,"endSec":3}],"markers":[]}"""

    @AfterTest fun clean() { root.deleteRecursively() }

    private fun fetcher(k7: TakeK7) = TakeFetcher(RemoteClient(k7, "tok"), files, mirror)

    @Test fun aTakeComesWithItsAudioItsRecordAndItsMomentsAndTheFileIsIndexed() {
        val k7 = TakeK7(record(), audio)
        val seen = mutableListOf<Pair<Long, Long>>()
        assertEquals("Rehearsal", fetcher(k7).fetch("t1") { h, t -> seen += h to t })
        assertContentEquals(audio, File(root, "Takes/take-1.m4a").readBytes())
        assertEquals(listOf("t1"), mirror.takes().map { it.id })
        assertEquals(1, mirror.moments("take-1.m4a").size)
        assertEquals(Mirror.FileEntry(audio.size.toLong(), sha256Hex(audio)), mirror.fileManifest()["Takes/take-1.m4a"])
        assertEquals(audio.size.toLong() to audio.size.toLong(), seen.last())
        assertFalse(File(root, "Takes/take-1.m4a.part").exists())
    }

    @Test fun aTakeAlreadyHereIsNotDownloadedAgain() {
        val k7 = TakeK7(record(), audio)
        fetcher(k7).fetch("t1")
        fetcher(k7).fetch("t1")
        assertEquals(listOf(0L), k7.downloads)
    }

    @Test fun aCutDownloadIsResumedFromItsPartAndChecked() {
        val k7 = TakeK7(record(), audio)
        File(root, "Takes").mkdirs()
        File(root, "Takes/take-1.m4a.part").writeBytes(audio.copyOfRange(0, 100_000))
        fetcher(k7).fetch("t1")
        assertEquals(listOf(100_000L), k7.downloads)
        assertContentEquals(audio, File(root, "Takes/take-1.m4a").readBytes())
    }

    @Test fun aK7ThatIgnoresTheRangeSendsTheWholeFileAndThePartIsWrittenOver() {
        val k7 = TakeK7(record(), audio).also { it.ignoreRange = true }
        File(root, "Takes").mkdirs()
        File(root, "Takes/take-1.m4a.part").writeBytes(ByteArray(50_000) { 9 })
        fetcher(k7).fetch("t1")
        assertContentEquals(audio, File(root, "Takes/take-1.m4a").readBytes())
    }

    @Test fun aPartOfAnotherFileIsDroppedAndTheTakeIsFetchedFromTheStart() {
        val k7 = TakeK7(record(), audio)
        File(root, "Takes").mkdirs()
        File(root, "Takes/take-1.m4a.part").writeBytes(ByteArray(100_000) { 7 })
        fetcher(k7).fetch("t1")
        assertEquals(listOf(100_000L, 0L), k7.downloads, "the wrong resume failed its digest, so it began again")
        assertContentEquals(audio, File(root, "Takes/take-1.m4a").readBytes())
    }

    @Test fun aFileThatDoesNotMatchItsDigestIsRefusedAndLeavesNothing() {
        val k7 = TakeK7(record(), audio).also { it.digest = "0".repeat(64) }
        assertEquals("bad_file", assertFailsWith<RemoteException> { fetcher(k7).fetch("t1") }.code)
        assertFalse(File(root, "Takes/take-1.m4a").exists())
        assertFalse(File(root, "Takes/take-1.m4a.part").exists())
        assertTrue(mirror.takes().isEmpty(), "a take with no sound is not shown")
    }

    @Test fun aRecordForAnotherTakeOrAFileOutsideTheTakesFolderIsRefused() {
        assertEquals("bad_record", assertFailsWith<RemoteException> { fetcher(TakeK7(record(id = "other"), audio)).fetch("t1") }.code)
        for (bad in listOf("../x.m4a", "a/b.m4a", "..")) {
            assertEquals("bad_record", assertFailsWith<RemoteException> { fetcher(TakeK7(record(path = bad), audio)).fetch("t1") }.code, bad)
        }
        assertNull(mirror.takes().firstOrNull())
        assertTrue(files.walk().isEmpty())
    }

    @Test fun anUnknownTakeAndARecordThatIsNotATakeAreErrors() {
        val k7 = TakeK7("{}", audio)
        assertEquals("bad_record", assertFailsWith<RemoteException> { fetcher(k7).fetch("t1") }.code)
        assertEquals(404, assertFailsWith<RemoteException> { TakeFetcher(RemoteClient(object : RemoteTransport by TakeK7("", audio) {
            override fun request(method: String, path: String, body: String?, token: String?) = Reply(404, """{"error":"not_found","message":"No such take."}""")
        }, "t"), files, mirror).fetch("zz") }.status)
        assertNotNull(files)
    }

    @Test fun aTakeWithNoAudioFileIsKeptByItsRecordAlone() {
        val k7 = TakeK7(record(path = ""), audio)
        fetcher(k7).fetch("t1")
        assertTrue(k7.downloads.isEmpty())
        assertEquals(listOf("t1"), mirror.takes().map { it.id })
    }
}
