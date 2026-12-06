package rocks.k7.rec.store

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

private fun song(id: String, title: String, favorite: Boolean = false, files: String = "") =
    """{"files":[$files],"song":{"id":"$id","title":"$title","favorite":$favorite,"capo":20,"tags":["a"]}}""".toByteArray()

private fun file(id: String, songId: String, position: Int, kind: String = "sheet") =
    """{"id":"$id","songId":"$songId","kind":"$kind","path":"Songs/$songId/$id.png","position":$position}"""

private fun take(id: String, path: String, moments: String = "", markers: String = "") =
    """{"take":{"id":"$id","songId":"s1","audioPath":"$path","envelope":[0.5,1]},"moments":[$moments],"markers":[$markers]}""".toByteArray()

class MirrorTest {
    private val db = MemoryDocStore()
    private val mirror = Mirror(db)

    @Test fun aSongRecordFillsTheRowsAndTheFilesInOrder() {
        assertTrue(mirror.apply("song-s1.json", song("s1", "Sinnerman", files = file("f2", "s1", 2) + "," + file("f1", "s1", 1))))
        assertEquals(listOf("f1", "f2"), mirror.files("s1").map { it.id })
        assertEquals(12, mirror.song("s1")?.capo, "a capo is held to 12")
        assertEquals(setOf("song-s1.json"), mirror.manifest().keys)
    }

    @Test fun favouritesComeFirstThenTitles() {
        mirror.apply("song-a.json", song("a", "Zebra", favorite = true))
        mirror.apply("song-b.json", song("b", "apple"))
        mirror.apply("song-c.json", song("c", "Mango"))
        assertEquals(listOf("a", "b", "c"), mirror.songs().map { it.id })
    }

    @Test fun theSameBytesChangeNothingAndNewBytesReplaceTheFiles() {
        mirror.apply("song-s1.json", song("s1", "A", files = file("f1", "s1", 1)))
        assertTrue(mirror.apply("song-s1.json", song("s1", "A", files = file("f1", "s1", 1))))
        mirror.apply("song-s1.json", song("s1", "B", files = file("f9", "s1", 1)))
        assertEquals("B", mirror.song("s1")?.title)
        assertEquals(listOf("f9"), mirror.files("s1").map { it.id })
    }

    @Test fun aRecordThatDoesNotDecodeChangesNothing() {
        mirror.apply("song-s1.json", song("s1", "A"))
        assertFalse(mirror.apply("song-s1.json", "{\"song\":".toByteArray()))
        assertFalse(mirror.apply("song-s2.json", "{}".toByteArray()))
        assertFalse(mirror.apply("notes.txt", "x".toByteArray()))
        assertEquals("A", mirror.song("s1")?.title)
        assertEquals(setOf("song-s1.json"), mirror.manifest().keys)
    }

    @Test fun aTakeRecordReplacesItsMomentsAndPinsByRecordingPath() {
        val m1 = """{"id":"m1","recordingPath":"Takes/t.m4a","startSec":4,"endSec":9}"""
        val k1 = """{"id":"k1","recordingPath":"Takes/t.m4a","atSec":2,"comment":"here"}"""
        mirror.apply("take-t1.json", take("t1", "Takes/t.m4a", m1, k1))
        assertEquals(listOf("m1"), mirror.moments("Takes/t.m4a").map { it.id })
        assertEquals(listOf(0.5f, 1f), mirror.takes("s1")[0].envelope)
        mirror.apply("take-t1.json", take("t1", "Takes/t.m4a", m1.replace("m1", "m2"), ""))
        assertEquals(listOf("m2"), mirror.moments("Takes/t.m4a").map { it.id })
        assertTrue(mirror.markers("Takes/t.m4a").isEmpty())
    }

    @Test fun absenceDeletesOnlyAtACommitThatNamesWhatStays() {
        mirror.apply("song-a.json", song("a", "A", files = file("f1", "a", 1)))
        mirror.apply("song-b.json", song("b", "B"))
        mirror.apply("take-t1.json", take("t1", "Takes/t.m4a", """{"id":"m1","recordingPath":"Takes/t.m4a"}"""))
        assertEquals(3, mirror.manifest().size, "a push that has not committed deletes nothing")
        assertEquals(listOf("song-a.json", "take-t1.json"), mirror.commit(setOf("song-b.json")).sorted())
        assertNull(mirror.song("a"))
        assertTrue(mirror.files("a").isEmpty())
        assertTrue(mirror.takes().isEmpty())
        assertTrue(mirror.moments("Takes/t.m4a").isEmpty())
        assertEquals(setOf("song-b.json"), mirror.manifest().keys)
    }

    @Test fun aFailedWriteLeavesTheRowsAsTheyWere() {
        mirror.apply("song-s1.json", song("s1", "A"))
        val broken = object : DocStore by db {
            override fun put(coll: Coll, id: String, json: String, ref: String) {
                if (coll == Coll.Songs) error("disk full")
                db.put(coll, id, json, ref)
            }
        }
        val failing = Mirror(broken)
        runCatching { failing.apply("song-s1.json", song("s1", "B")) }
        assertEquals("A", mirror.song("s1")?.title)
    }

    @Test fun aSearchWantsEveryWordInTheTitleTheArtistOrATag() {
        val song = Song("s", "", "Sinnerman", "Nina Simone", listOf("jazz", "live"), 0.0, "", false, 0)
        assertTrue(song.matches(""))
        assertTrue(song.matches("sinner NINA"))
        assertTrue(song.matches("jazz"))
        assertFalse(song.matches("jazz rock"))
        assertFalse(song.matches("zzz"))
    }

    @Test fun tagsAreListedOnceAndAPickKeepsTheSongsThatCarryEveryOne() {
        fun song(id: String, vararg tags: String) = Song(id, "", id, "", tags.toList(), 0.0, "", false, 0)
        val songs = listOf(song("a", "Rock", "drop D"), song("b", "rock"), song("c"))
        assertEquals(listOf("drop D", "Rock"), songs.allTags())
        assertEquals(listOf("a", "b", "c"), songs.tagged(emptySet()).map { it.id })
        assertEquals(listOf("a", "b"), songs.tagged(setOf("rock")).map { it.id })
        assertEquals(listOf("a"), songs.tagged(setOf("Rock", "drop d")).map { it.id })
        assertTrue(songs.tagged(setOf("jazz")).isEmpty())
    }
}
