// RemoteState.kt: what a K7 says about its recording, read from the JSON of docs/remote.md.
// A field that is missing or of another type reads as its zero, as on the iPhone's side of the wire.
package rocks.k7.rec.remote

import rocks.k7.rec.store.Row

enum class Phase { Idle, Recording, Paused }

enum class RestCause { User, InputLost, Interrupted }

data class RemoteState(
    val phase: Phase = Phase.Idle,
    val elapsed: Double = 0.0,
    /** 0 to 1 on the K7's decibel scale. */
    val level: Double = 0.0,
    val songId: String = "",
    val songTitle: String = "",
    val pauseCause: RestCause? = null,
    val failure: String? = null,
    val takeId: String? = null,
    val samples: List<Float> = emptyList(),
    val windowStart: Double = 0.0,
    val moments: Int = 0,
    val controller: String? = null,
    val seq: Int = 0,
) {
    companion object {
        fun from(r: Row): RemoteState = RemoteState(
            phase = when (r.string("state")) { "recording" -> Phase.Recording; "paused" -> Phase.Paused; else -> Phase.Idle },
            elapsed = r.double("elapsed"), level = r.double("level"),
            songId = r.string("songId"), songTitle = r.string("songTitle"),
            pauseCause = when (r.string("pauseCause")) { "user" -> RestCause.User; "inputLost" -> RestCause.InputLost; "interrupted" -> RestCause.Interrupted; else -> null },
            failure = r.string("failure").ifEmpty { null }, takeId = r.string("takeId").ifEmpty { null },
            samples = r.floats("samples"), windowStart = r.double("windowStart"), moments = r.int("moments"),
            controller = r.string("controller").ifEmpty { null }, seq = r.int("seq"),
        )

        fun parse(json: String): RemoteState = from(Row.parse(json))
    }
}

data class RemoteSong(val id: String, val title: String, val artist: String)

/** An order the K7 refused or could not carry out, with the words to show. */
class RemoteException(val status: Int, val code: String, message: String) : Exception(message)

/** A take a K7 holds; the record is fetched by id. */
data class RemoteTake(val id: String, val title: String, val songId: String, val createdAt: Double, val duration: Double, val audioName: String, val size: Long)
