// Sse.kt: the events of a `text/event-stream` read line by line from a stream, comments (heartbeats) skipped.
package rocks.k7.rec.remote

import java.io.BufferedReader
import java.io.InputStream

data class SseEvent(val id: String?, val name: String, val data: String)

object Sse {
    /** The events of `input` until it ends; a block with no data (a comment) is not an event. */
    fun events(input: InputStream): Sequence<SseEvent> = sequence {
        val reader: BufferedReader = input.bufferedReader()
        var id: String? = null
        var name = "message"
        val data = StringBuilder()
        while (true) {
            val line = reader.readLine() ?: break
            when {
                line.isEmpty() -> {
                    if (data.isNotEmpty()) yield(SseEvent(id, name, data.toString()))
                    id = null; name = "message"; data.clear()
                }
                line.startsWith(":") -> Unit
                line.startsWith("id:") -> id = line.substring(3).trim()
                line.startsWith("event:") -> name = line.substring(6).trim()
                line.startsWith("data:") -> { if (data.isNotEmpty()) data.append('\n'); data.append(line.substring(5).removePrefix(" ")) }
            }
        }
    }
}
