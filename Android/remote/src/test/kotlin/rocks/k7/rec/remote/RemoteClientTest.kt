package rocks.k7.rec.remote

import rocks.k7.rec.sync.Pairing
import java.io.ByteArrayInputStream
import java.io.InputStream
import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** A K7 in memory: the replies it is told to give, the calls it was asked. */
private class FakeK7(val fingerprints: List<ByteArray> = listOf(ByteArray(32) { it.toByte() })) : RemoteTransport {
    val calls = mutableListOf<String>()
    val bodies = mutableListOf<String?>()
    val replies = ArrayDeque<Reply>()
    var stream: String = ""
    private val seen = mutableListOf<ByteArray>()
    override val seenFingerprints: List<ByteArray> get() = seen

    override fun request(method: String, path: String, body: String?, token: String?): Reply {
        calls += "$method $path${token?.let { " [$it]" } ?: ""}"
        bodies += body
        // Each call shows the next certificate, as a connection would.
        seen += fingerprints[minOf(calls.size - 1, fingerprints.size - 1)]
        return replies.removeFirstOrNull() ?: Reply(200, "{}")
    }

    override fun stream(path: String, token: String): InputStream = ByteArrayInputStream(stream.toByteArray())
    override fun download(path: String, token: String, from: Long) = Download(200, emptyMap(), ByteArrayInputStream(ByteArray(0)))
}

class RemoteClientTest {
    @Test fun pairingAnswersTheCodeWithAProofOverTheFingerprintSeen() {
        val k7 = FakeK7()
        k7.replies += Reply(401, """{"error":"unauthorized"}""")
        k7.replies += Reply(200, """{"token":"abc123"}""")
        val (token, fp) = RemoteClient.pair(k7, "123456", "Pixel")
        assertEquals("abc123", token)
        assertContentEquals(ByteArray(32) { it.toByte() }, fp)
        assertEquals(listOf("GET /remote/state", "POST /pair"), k7.calls)
        val proof = Pairing.proof("123456", fp)
        assertTrue(k7.bodies[1]!!.contains(proof) && k7.bodies[1]!!.contains("\"name\":\"Pixel\""))
    }

    @Test fun aWrongCodeIsSaidSoAndAnotherCertificateMidwayIsRefused() {
        val wrong = FakeK7().also { it.replies += Reply(401, "{}"); it.replies += Reply(401, "{}") }
        val e = assertFailsWith<RemoteException> { RemoteClient.pair(wrong, "000000", "P") }
        assertEquals(401, e.status)
        val swapped = FakeK7(listOf(ByteArray(32) { 1 }, ByteArray(32) { 2 })).also { it.replies += Reply(401, "{}"); it.replies += Reply(200, """{"token":"t"}""") }
        assertEquals("wrong_certificate", assertFailsWith<RemoteException> { RemoteClient.pair(swapped, "123456", "P") }.code)
    }

    @Test fun theStateIsReadWithZerosForWhatIsMissing() {
        val k7 = FakeK7()
        k7.replies += Reply(200, """{"state":"paused","elapsed":12.5,"level":0.4,"songId":"s1","songTitle":"Hallelujah","pauseCause":"inputLost","samples":[0.1,0.9],"windowStart":3,"moments":2,"controller":"Pixel","seq":9}""")
        val s = RemoteClient(k7, "tok").state()
        assertEquals(Phase.Paused, s.phase)
        assertEquals(12.5, s.elapsed)
        assertEquals(RestCause.InputLost, s.pauseCause)
        assertEquals(listOf(0.1f, 0.9f), s.samples)
        assertEquals("Pixel", s.controller)
        assertNull(s.failure)
        assertEquals(Phase.Idle, RemoteState.parse("{}").phase)
        assertEquals("GET /remote/state [tok]", k7.calls[0])
    }

    @Test fun theOrdersGoToTheirRoutesWithTheSongAndAnEmptyBodyOtherwise() {
        val k7 = FakeK7()
        val c = RemoteClient(k7, "tok")
        c.record("s1"); c.record(null); c.pause(); c.resume(); c.stop()
        assertEquals(listOf("POST /remote/record [tok]", "POST /remote/record [tok]", "POST /remote/pause [tok]", "POST /remote/resume [tok]", "POST /remote/stop [tok]"), k7.calls)
        assertEquals<List<String?>>(listOf("""{"songId":"s1"}""", "{}", "{}", "{}", "{}"), k7.bodies)
    }

    @Test fun aRefusalBecomesAnExceptionWithTheK7sOwnWords() {
        val k7 = FakeK7()
        k7.replies += Reply(422, """{"error":"start_failed","message":"Allow the microphone for K7 REC in Settings."}""")
        k7.replies += Reply(409, """{"error":"already_recording","message":"A take is already running."}""")
        k7.replies += Reply(500, "not json")
        val c = RemoteClient(k7, "tok")
        val a = assertFailsWith<RemoteException> { c.record(null) }
        assertEquals(422, a.status); assertEquals("start_failed", a.code); assertEquals("Allow the microphone for K7 REC in Settings.", a.message)
        assertEquals("already_recording", assertFailsWith<RemoteException> { c.record(null) }.code)
        assertEquals("http_500", assertFailsWith<RemoteException> { c.stop() }.code)
    }

    @Test fun songsAreListed() {
        val k7 = FakeK7()
        k7.replies += Reply(200, """[{"id":"s1","title":"Sinnerman","artist":"Nina Simone"},{"id":"s2","title":"Untitled","artist":""}]""")
        assertEquals(listOf(RemoteSong("s1", "Sinnerman", "Nina Simone"), RemoteSong("s2", "Untitled", "")), RemoteClient(k7, "t").songs())
    }

    @Test fun theEventStreamYieldsStatesAndSkipsHeartbeatsAndOtherEvents() {
        val k7 = FakeK7()
        k7.stream = ":\n\nid: 1\nevent: state\ndata: {\"state\":\"recording\",\"elapsed\":1.5,\"seq\":1}\n\n" +
            "event: other\ndata: {}\n\n:\n\nid: 2\nevent: state\ndata: {\"state\":\"idle\",\"seq\":2}\n\n"
        val states = RemoteClient(k7, "t").events(k7.stream("/remote/events", "t")).toList()
        assertEquals(listOf(Phase.Recording, Phase.Idle), states.map { it.phase })
        assertEquals(listOf(1, 2), states.map { it.seq })
    }
}

class SseTest {
    @Test fun anEventHasItsIdNameAndJoinedData() {
        val e = Sse.events(ByteArrayInputStream("id: 7\nevent: state\ndata: a\ndata: b\n\n".toByteArray())).toList()
        assertEquals(listOf(SseEvent("7", "state", "a\nb")), e)
    }

    @Test fun aBlockWithoutDataAndAStreamCutShortYieldNothing() {
        assertTrue(Sse.events(ByteArrayInputStream(":\n\nid: 3\n\n".toByteArray())).toList().isEmpty())
        assertTrue(Sse.events(ByteArrayInputStream("data: half".toByteArray())).toList().isEmpty(), "an event not ended by its blank line is not delivered")
    }
}
