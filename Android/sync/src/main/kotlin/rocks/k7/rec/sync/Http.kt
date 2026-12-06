// Http.kt: a small HTTP/1.1 server over any ServerSocket (TLS or plain): fixed-length bodies, keep-alive, no chunking.
// What a reader gets wrong: a body is a bounded stream, read by the handler; what it leaves unread is skipped.
package rocks.k7.rec.sync

import java.io.ByteArrayOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors

class HttpRequest(
    val method: String,
    /** The path, percent-decoded, without its query. */
    val path: String,
    /** Lower-case names. */
    val headers: Map<String, String>,
    val contentLength: Long,
    val body: InputStream,
) {
    fun header(name: String): String? = headers[name.lowercase()]
    fun bearer(): String? = header("authorization")?.takeIf { it.startsWith("Bearer ") }?.substring(7)?.trim()
    fun readBody(limit: Long): ByteArray {
        if (contentLength > limit) throw HttpError(413, "body too large")
        return body.readNBytes(contentLength.toInt())
    }
}

class HttpResponse(val status: Int, val body: ByteArray = ByteArray(0), val headers: Map<String, String> = emptyMap()) {
    companion object {
        fun json(status: Int, text: String) =
            HttpResponse(status, text.toByteArray(), mapOf("Content-Type" to "application/json"))
    }
}

/** An error a handler gives up with; the server answers it and keeps the connection if the body was read. */
class HttpError(val status: Int, message: String) : Exception(message)

typealias HttpHandler = (HttpRequest) -> HttpResponse

object Http {
    private const val MAX_HEAD = 16 * 1024

    private val reasons = mapOf(
        200 to "OK", 204 to "No Content", 400 to "Bad Request", 401 to "Unauthorized", 404 to "Not Found",
        409 to "Conflict", 411 to "Length Required", 413 to "Payload Too Large", 416 to "Range Not Satisfiable",
        422 to "Unprocessable Content", 429 to "Too Many Requests", 500 to "Internal Server Error", 501 to "Not Implemented",
    )

    /** Percent-decoding by bytes, so UTF-8 names survive and `+` stays a plus. */
    fun decode(s: String): String {
        val out = ByteArrayOutputStream()
        var i = 0
        while (i < s.length) {
            val hex = if (s[i] == '%' && i + 2 < s.length) s.substring(i + 1, i + 3).toIntOrNull(16) else null
            if (hex != null && s.substring(i + 1, i + 3).none { it == '+' || it == '-' }) {
                out.write(hex); i += 3
            } else {
                val cp = s.codePointAt(i)
                out.write(String(Character.toChars(cp)).toByteArray(Charsets.UTF_8)); i += Character.charCount(cp)
            }
        }
        return out.toString(Charsets.UTF_8)
    }

    private fun readHead(input: InputStream): String? {
        val buf = ByteArrayOutputStream()
        var tail = 0
        while (buf.size() < MAX_HEAD) {
            val b = input.read()
            if (b < 0) return if (buf.size() == 0) null else throw IOException("connection closed inside a request")
            buf.write(b)
            tail = if (b == '\r'.code || b == '\n'.code) tail + 1 else 0
            if (tail >= 4 && buf.toString(Charsets.ISO_8859_1).endsWith("\r\n\r\n")) return buf.toString(Charsets.ISO_8859_1)
        }
        throw HttpError(400, "header too large")
    }

    /** The next request on a connection, or null when the peer closed it between requests. */
    fun readRequest(input: InputStream): HttpRequest? {
        var head = readHead(input) ?: return null
        head = head.trimEnd()
        val lines = head.split("\r\n")
        val parts = lines[0].split(" ")
        if (parts.size != 3 || !parts[2].startsWith("HTTP/1.")) throw HttpError(400, "bad request line")
        val headers = HashMap<String, String>()
        for (l in lines.drop(1)) {
            val c = l.indexOf(':')
            if (c <= 0) throw HttpError(400, "bad header")
            headers[l.substring(0, c).trim().lowercase()] = l.substring(c + 1).trim()
        }
        if (headers["transfer-encoding"] != null) throw HttpError(501, "chunked bodies are not accepted")
        val length = headers["content-length"]?.toLongOrNull() ?: 0L
        if (length < 0) throw HttpError(400, "bad length")
        val path = decode(parts[1].substringBefore('?'))
        return HttpRequest(parts[0], path, headers, length, Bounded(input, length))
    }

    fun write(out: OutputStream, response: HttpResponse, keepAlive: Boolean) {
        val head = StringBuilder("HTTP/1.1 ${response.status} ${reasons[response.status] ?: "Status"}\r\n")
        head.append("Content-Length: ${response.body.size}\r\n")
        head.append("Connection: ${if (keepAlive) "keep-alive" else "close"}\r\n")
        for ((k, v) in response.headers) head.append("$k: $v\r\n")
        head.append("\r\n")
        out.write(head.toString().toByteArray(Charsets.ISO_8859_1))
        out.write(response.body)
        out.flush()
    }

    /** At most `limit` bytes of `input`; reaching the end of the limit is the end of the stream. */
    class Bounded(private val input: InputStream, private var left: Long) : InputStream() {
        override fun read(): Int {
            if (left <= 0) return -1
            val b = input.read()
            if (b >= 0) left--
            return b
        }

        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (left <= 0) return -1
            val n = input.read(b, off, minOf(len.toLong(), left).toInt())
            if (n > 0) left -= n
            return n
        }

        val remaining: Long get() = left
    }
}

/** Serves `handler` on `socket`, one thread per connection, at most `maxConnections` at once. */
class HttpServer(private val socket: ServerSocket, private val handler: HttpHandler, maxConnections: Int = 4) {
    private val pool = Executors.newFixedThreadPool(maxConnections + 1)
    @Volatile private var running = false
    val port: Int get() = socket.localPort

    fun start() {
        running = true
        pool.execute {
            while (running) {
                val client = try { socket.accept() } catch (e: IOException) { break }
                try { pool.execute { serve(client) } } catch (e: Exception) { client.close() }
            }
        }
    }

    fun stop() {
        running = false
        runCatching { socket.close() }
        pool.shutdownNow()
    }

    private fun serve(client: Socket) {
        client.use {
            client.soTimeout = 30_000
            val input = client.getInputStream().buffered()
            val out = client.getOutputStream().buffered()
            try {
                while (running) {
                    val request = try { Http.readRequest(input) } catch (e: HttpError) {
                        Http.write(out, HttpResponse(e.status), false); return
                    } ?: return
                    val response = try { handler(request) } catch (e: HttpError) { HttpResponse(e.status) } catch (e: IOException) { return } catch (e: Exception) { HttpResponse(500) }
                    val bounded = request.body as Http.Bounded
                    val clean = bounded.remaining == 0L || runCatching { bounded.skip(bounded.remaining); bounded.remaining == 0L }.getOrDefault(false)
                    val keep = clean && request.header("connection")?.lowercase() != "close"
                    Http.write(out, response, keep)
                    if (!keep) return
                }
            } catch (e: IOException) {
                // A cut connection ends here; what a handler wrote stays for a resumed push.
            }
        }
    }
}
