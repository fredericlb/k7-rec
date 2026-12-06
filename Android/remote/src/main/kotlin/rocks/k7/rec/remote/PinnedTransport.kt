// PinnedTransport.kt: HTTPS to one K7, trusted by the SHA-256 of its certificate and by nothing else (docs/remote.md).
// What a reader gets wrong: the system's trust and the host name are not asked; with no pinned fingerprint every
// certificate is accepted and noted, which is for the pairing connection only.
package rocks.k7.rec.remote

import java.io.InputStream
import java.net.URL
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.X509Certificate
import java.util.Collections
import javax.net.ssl.HostnameVerifier
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.X509TrustManager

/** `answerTimeoutMs` is how long an order may wait: a first take waits for a person to allow the K7's microphone. */
class PinnedTransport(private val host: String, private val port: Int, private val pinned: ByteArray?, private val answerTimeoutMs: Int = 15_000) : RemoteTransport {
    private val seen = Collections.synchronizedList(mutableListOf<ByteArray>())
    override val seenFingerprints: List<ByteArray> get() = synchronized(seen) { seen.toList() }

    private val trust = object : X509TrustManager {
        override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) = Unit
        override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
            val fp = MessageDigest.getInstance("SHA-256").digest(chain[0].encoded)
            seen += fp
            if (pinned != null && !MessageDigest.isEqual(pinned, fp)) throw CertificateException("This is not the K7 that was paired.")
        }

        override fun getAcceptedIssuers() = emptyArray<X509Certificate>()
    }
    private val context = SSLContext.getInstance("TLS").apply { init(null, arrayOf(trust), null) }

    private fun open(method: String, path: String, token: String?, readTimeoutMs: Int): HttpsURLConnection =
        (URL("https://$host:$port$path").openConnection() as HttpsURLConnection).apply {
            sslSocketFactory = context.socketFactory
            hostnameVerifier = HostnameVerifier { _, _ -> true }
            requestMethod = method
            connectTimeout = 5_000
            readTimeout = readTimeoutMs
            if (token != null) setRequestProperty("Authorization", "Bearer $token")
        }

    override fun request(method: String, path: String, body: String?, token: String?): Reply {
        val c = open(method, path, token, answerTimeoutMs)
        try {
            if (body != null) {
                c.doOutput = true
                c.setRequestProperty("Content-Type", "application/json")
                val bytes = body.toByteArray()
                c.setFixedLengthStreamingMode(bytes.size)
                c.outputStream.use { it.write(bytes) }
            }
            val status = c.responseCode
            val text = (if (status >= 400) c.errorStream else c.inputStream)?.bufferedReader()?.readText().orEmpty()
            return Reply(status, text)
        } finally {
            c.disconnect()
        }
    }

    override fun download(path: String, token: String, from: Long): Download {
        val c = open("GET", path, token, 30_000)
        if (from > 0) c.setRequestProperty("Range", "bytes=$from-")
        val status = c.responseCode
        if (status >= 400) throw RemoteClient.errorOf(Reply(status, c.errorStream?.bufferedReader()?.readText().orEmpty()).let { r -> if (status == 416) Reply(416, """{"error":"range","message":"The K7 holds a shorter file."}""") else r })
        val headers = c.headerFields.filterKeys { it != null }.mapKeys { it.key.lowercase() }.mapValues { it.value.first() }
        return Download(status, headers, c.inputStream)
    }

    /** A state stream: a quiet link still sends a comment every 15 seconds, so 40 without a byte is a dead one. */
    override fun stream(path: String, token: String): InputStream {
        val c = open("GET", path, token, 40_000)
        if (c.responseCode != 200) throw RemoteClient.errorOf(Reply(c.responseCode, c.errorStream?.bufferedReader()?.readText().orEmpty()))
        return c.inputStream
    }
}
