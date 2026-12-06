// RemoteClient.kt: a phone's side of docs/remote.md over a transport: pair, read the state, give the four orders.
// What a reader gets wrong: the proof is over the fingerprint the phone SAW on this very connection; the transport
// says which, and a pairing whose connections showed more than one certificate is refused.
package rocks.k7.rec.remote

import rocks.k7.rec.store.Json
import rocks.k7.rec.store.Row
import rocks.k7.rec.sync.Pairing
import rocks.k7.rec.sync.hex
import java.io.InputStream

data class Reply(val status: Int, val body: String)

/** An open file answer: its status, its headers with lower-case names, and the bytes. */
class Download(val status: Int, val headers: Map<String, String>, val input: InputStream)

interface RemoteTransport {
    fun request(method: String, path: String, body: String?, token: String?): Reply

    /** An open event stream; the caller closes it. */
    fun stream(path: String, token: String): InputStream

    /** A file's bytes from `from` on (a `Range` request when `from` is above 0); the caller closes the stream. */
    fun download(path: String, token: String, from: Long): Download

    /** The certificate fingerprints seen on this transport's connections, in order. */
    val seenFingerprints: List<ByteArray>
}

/** A K7 this phone has paired with, as it is kept. */
data class PairedK7(val name: String, val host: String, val port: Int, val fingerprintHex: String, val token: String, val service: String? = null)

class RemoteClient(private val transport: RemoteTransport, private val token: String?) {
    companion object {
        /** Pairs with the K7 behind `transport`, which must accept any certificate and note what it saw. */
        fun pair(transport: RemoteTransport, code: String, phoneName: String): Pair<String, ByteArray> {
            // Any request shows the certificate; the answer (a 401) is not used.
            transport.request("GET", "/remote/state", null, null)
            val fingerprint = transport.seenFingerprints.firstOrNull() ?: throw RemoteException(0, "no_certificate", "The K7 showed no certificate.")
            val body = Json.write(mapOf("proof" to Pairing.proof(code, fingerprint), "name" to phoneName))
            val reply = transport.request("POST", "/pair", body, null)
            // A connection that showed another certificate meanwhile is not the one the proof was made for.
            if (transport.seenFingerprints.map { hex(it) }.toSet().size != 1) throw RemoteException(0, "wrong_certificate", "This is not the K7 that was paired.")
            if (reply.status == 401) throw RemoteException(401, "unauthorized", "The code was wrong, or it was used already. Ask the K7 for a new one.")
            if (reply.status != 200) throw errorOf(reply)
            return (Row.parse(reply.body).string("token")) to fingerprint
        }

        internal fun errorOf(reply: Reply): RemoteException {
            val row = runCatching { Row.parse(reply.body) }.getOrNull()
            return RemoteException(reply.status, row?.string("error").orEmpty().ifEmpty { "http_${reply.status}" }, row?.string("message").orEmpty().ifEmpty { "The K7 answered ${reply.status}." })
        }
    }

    private fun call(method: String, path: String, body: String? = null): Reply {
        val reply = transport.request(method, path, body ?: if (method == "POST") "{}" else null, token)
        if (reply.status !in 200..299) throw errorOf(reply)
        return reply
    }

    fun state(): RemoteState = RemoteState.parse(call("GET", "/remote/state").body)

    fun songs(): List<RemoteSong> =
        ((Json.parse(call("GET", "/remote/songs").body) as? List<*>) ?: emptyList<Any?>()).mapNotNull {
            (it as? Map<*, *>)?.let { m -> RemoteSong(m["id"] as? String ?: return@let null, m["title"] as? String ?: "", m["artist"] as? String ?: "") }
        }

    fun record(songId: String?): RemoteState =
        RemoteState.parse(call("POST", "/remote/record", Json.write(if (songId == null) emptyMap<String, Any>() else mapOf("songId" to songId))).body)

    fun takes(): List<RemoteTake> =
        ((Json.parse(call("GET", "/remote/takes").body) as? List<*>) ?: emptyList<Any?>()).mapNotNull { m ->
            val r = (m as? Map<*, *>)?.let { Row(it.entries.associate { e -> e.key as String to e.value }) } ?: return@mapNotNull null
            RemoteTake(r.string("id").ifEmpty { return@mapNotNull null }, r.string("title"), r.string("songId"), r.double("createdAt"), r.double("duration"), r.string("audioName"), r.double("size").toLong())
        }

    /** A take's record as the K7 writes it, byte for byte, since its hash is what the mirror keeps. */
    fun takeRecord(id: String): ByteArray = call("GET", "/remote/takes/$id").body.toByteArray()

    fun downloadAudio(id: String, from: Long): Download =
        transport.download("/remote/takes/$id/audio", token ?: throw RemoteException(401, "unauthorized", "Pair first."), from)

    fun pause(): RemoteState = RemoteState.parse(call("POST", "/remote/pause").body)
    fun resume(): RemoteState = RemoteState.parse(call("POST", "/remote/resume").body)
    fun stop(): RemoteState = RemoteState.parse(call("POST", "/remote/stop").body)

    /** The states the K7 sends, as they come, until the stream ends or fails. */
    fun events(input: InputStream): Sequence<RemoteState> =
        Sse.events(input).filter { it.name == "state" }.mapNotNull { runCatching { RemoteState.parse(it.data) }.getOrNull() }

    fun openEvents(): InputStream = transport.stream("/remote/events", token ?: throw RemoteException(401, "unauthorized", "Pair first."))
}
