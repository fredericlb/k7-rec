// Playback.kt: what the song's transport needs of a sound source, and the one for a single file (MediaPlayer).
// What a reader gets wrong: pitch is a playback parameter set at play time, since setting it on a paused player starts it.
package rocks.k7.rec.android.audio

import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.PlaybackParams
import java.io.File
import kotlin.math.pow

interface Playback {
    val isPlaying: Boolean
    val positionMs: Int
    val durationMs: Int
    fun play()
    fun pause()
    fun seek(ms: Int)

    /** The pitch moved by so many semitones, the tempo kept. */
    fun setSemitones(n: Int)
    fun release()
}

fun pitchRatio(semitones: Int): Float = 2.0.pow(semitones / 12.0).toFloat()

class FilePlayback(file: File) : Playback {
    private val player = MediaPlayer().apply {
        setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
        setDataSource(file.path)
        prepare()
    }
    private var semitones = 0
    private var finished = false

    init { player.setOnCompletionListener { finished = true } }

    override val isPlaying get() = player.isPlaying
    override val positionMs get() = player.currentPosition
    override val durationMs get() = player.duration

    override fun play() {
        if (finished) { player.seekTo(0); finished = false }
        applyPitch()
        player.start()
    }

    override fun pause() { if (player.isPlaying) player.pause() }

    override fun seek(ms: Int) { finished = false; player.seekTo(ms.coerceIn(0, durationMs)) }

    override fun setSemitones(n: Int) {
        semitones = n
        if (player.isPlaying) applyPitch()
    }

    private fun applyPitch() {
        player.playbackParams = PlaybackParams().setSpeed(1f).setPitch(pitchRatio(semitones))
    }

    override fun release() = player.release()
}
