// SongAudio.kt: the song's one transport over three sources: the song, its instrumental, or its four stems mixed.
// What a reader gets wrong: a switch of source carries the position and the playing state over; a source that cannot open is refused.
package rocks.k7.rec.android.audio

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import rocks.k7.rec.text.Stem
import rocks.k7.rec.text.StemMix
import java.io.File

enum class AudioSource(val label: String) { Song("Song"), Instrumental("Instrumental"), Stems("Stems") }

class SongAudio(
    private val master: File?,
    private val instrumental: File?,
    private val stems: Map<Stem, File>?,
    semitones: Int,
) {
    val hasSong get() = master != null
    val hasInstrumental get() = instrumental != null
    val hasStems get() = stems != null

    var source by mutableStateOf(AudioSource.Song)
        private set
    var playing by mutableStateOf(false)
        private set
    var positionMs by mutableIntStateOf(0)
        private set
    var durationMs by mutableIntStateOf(0)
        private set
    var mix by mutableStateOf(StemMix())
        private set
    var failure by mutableStateOf<String?>(null)
        private set

    private var semitones = semitones
    private var current: Playback? = null

    init {
        val first = if (hasSong) AudioSource.Song else if (hasInstrumental) AudioSource.Instrumental else AudioSource.Stems
        open(first)?.let { current = it; source = first; durationMs = it.durationMs }
    }

    val available get() = current != null

    private fun open(which: AudioSource): Playback? = try {
        when (which) {
            AudioSource.Song -> master?.let { FilePlayback(it) }
            AudioSource.Instrumental -> instrumental?.let { FilePlayback(it) }
            AudioSource.Stems -> stems?.let { StemPlayback(it).also { p -> p.mix = mix } }
        }?.also { it.setSemitones(semitones) }
    } catch (e: Exception) {
        failure = "This audio cannot be played: ${e.message}"
        null
    }

    /** Switches the source, keeping where the song is and whether it plays. */
    fun choose(which: AudioSource) {
        if (which == source) return
        val at = current?.positionMs ?: 0
        val was = playing
        val next = open(which) ?: return
        current?.release()
        current = next
        source = which
        durationMs = next.durationMs
        next.seek(at)
        if (was) next.play()
        refresh()
    }

    fun toggle() {
        val p = current ?: return
        if (p.isPlaying) p.pause() else p.play()
        refresh()
    }

    /** Called with the new state whenever playing starts or stops, whoever asked: the bar, the lock screen, a call. */
    var onState: ((Boolean) -> Unit)? = null

    fun pause() { current?.let { if (it.isPlaying) { it.pause(); refresh() } } }

    fun seek(ms: Int) { current?.seek(ms); refresh() }

    fun setSemitones(n: Int) { semitones = n; current?.setSemitones(n) }

    fun updateMix(next: StemMix) {
        mix = next
        (current as? StemPlayback)?.mix = next
    }

    /** Reads the position and the playing state the screen shows; called a few times a second while it is open. */
    fun refresh() {
        val p = current ?: return
        positionMs = p.positionMs
        val now = p.isPlaying
        if (now != playing) { playing = now; onState?.invoke(now) }
    }

    fun release() {
        current?.release()
        current = null
        playing = false
    }
}

/** One take's playback: play, pause, seek, and a span played in a loop; the file is a take of the iPhone's. */
class TakeAudio(file: java.io.File) {
    private val player = FilePlayback(file)
    var playing by mutableStateOf(false)
        private set
    var positionMs by mutableIntStateOf(0)
        private set
    val durationMs get() = player.durationMs

    /** The span playing in a loop, in ms, or null when the whole take plays. */
    var span by mutableStateOf<IntRange?>(null)
        private set

    fun toggle() {
        if (player.isPlaying) player.pause() else { span = null; player.play() }
        refresh()
    }

    fun seek(ms: Int) { player.seek(ms); refresh() }

    /** A highlight plays from its start and again, until paused; a tap on the one playing pauses it. */
    fun toggleSpan(startMs: Int, endMs: Int) {
        if (player.isPlaying && span == startMs..endMs) { player.pause(); refresh(); return }
        span = startMs..endMs
        player.seek(startMs)
        player.play()
        refresh()
    }

    fun refresh() {
        span?.let { if (player.isPlaying && player.positionMs >= it.last) player.seek(it.first) }
        positionMs = player.positionMs
        playing = player.isPlaying
    }

    fun release() = player.release()
}
