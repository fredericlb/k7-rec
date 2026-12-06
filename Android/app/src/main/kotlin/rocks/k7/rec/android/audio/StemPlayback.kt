// StemPlayback.kt: four stems decoded in step and summed into one AudioTrack, so they cannot drift apart.
// What a reader gets wrong: the worker thread owns the streams; the UI thread only sets a command and wakes it.
package rocks.k7.rec.android.audio

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.media.PlaybackParams
import rocks.k7.rec.text.Stem
import rocks.k7.rec.text.StemMix
import java.io.File

class StemPlayback(files: Map<Stem, File>) : Playback {
    private val order = Stem.entries
    private val streams = order.map { PcmStream(files.getValue(it)) }
    private val rate = streams[0].sampleRate
    override val durationMs = (streams.minOf { it.durationUs } / 1000).toInt()

    @Volatile var mix = StemMix()

    private val track: AudioTrack
    private val lock = Object()
    private var wantPlay = false
    private var seekFrame = -1L
    private var released = false
    private var ended = false
    private var baseFrame = 0L
    private var headAtBase = 0
    private var semitones = 0

    init {
        require(streams.all { it.sampleRate == rate }) { "the stems do not share one sample rate" }
        val min = AudioTrack.getMinBufferSize(rate, AudioFormat.CHANNEL_OUT_STEREO, AudioFormat.ENCODING_PCM_16BIT)
        track = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate).setEncoding(AudioFormat.ENCODING_PCM_16BIT).setChannelMask(AudioFormat.CHANNEL_OUT_STEREO).build())
            .setBufferSizeInBytes(maxOf(min, rate * 4 / 4))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()
        Thread(::run, "stem-mixer").start()
    }

    override val isPlaying get() = synchronized(lock) { wantPlay && !ended }

    override val positionMs: Int
        get() = synchronized(lock) {
            if (released) return 0
            val frame = if (seekFrame >= 0) seekFrame else baseFrame + maxOf(0, track.playbackHeadPosition - headAtBase)
            minOf(durationMs.toLong(), frame * 1000 / rate).toInt()
        }

    override fun play() = synchronized(lock) {
        if (wantPlay && !ended) return@synchronized
        if (ended) { seekFrame = 0; ended = false }
        wantPlay = true
        applyPitch()
        track.play()
        lock.notifyAll()
    }

    override fun pause() = synchronized(lock) {
        wantPlay = false
        track.pause()
    }

    override fun seek(ms: Int) = synchronized(lock) {
        seekFrame = ms.coerceIn(0, durationMs).toLong() * rate / 1000
        ended = false
        // A flush of a paused track also frees a write the worker is blocked in.
        track.pause()
        track.flush()
        lock.notifyAll()
    }

    override fun setSemitones(n: Int) = synchronized(lock) {
        semitones = n
        if (wantPlay) applyPitch()
    }

    private fun applyPitch() { track.playbackParams = PlaybackParams().setSpeed(1f).setPitch(pitchRatio(semitones)) }

    override fun release() {
        synchronized(lock) { released = true; wantPlay = false; lock.notifyAll() }
        runCatching { track.pause(); track.flush() }
    }

    private fun run() {
        val chunk = 4096
        val bufs = List(streams.size) { ShortArray(chunk * 2) }
        val out = ShortArray(chunk * 2)
        val gains = FloatArray(streams.size)
        try {
            while (true) {
                synchronized(lock) {
                    while (!released && (!wantPlay || ended) && seekFrame < 0) lock.wait()
                    if (released) return
                    if (seekFrame >= 0) {
                        val us = seekFrame * 1_000_000 / rate
                        streams.forEach { it.seekTo(us) }
                        baseFrame = seekFrame
                        headAtBase = track.playbackHeadPosition
                        seekFrame = -1
                        if (wantPlay) track.play()
                    }
                }
                var n = 0
                for ((k, s) in streams.withIndex()) {
                    val got = s.read(bufs[k], chunk)
                    java.util.Arrays.fill(bufs[k], got * 2, chunk * 2, 0)
                    n = maxOf(n, got)
                }
                if (n == 0) {
                    synchronized(lock) { ended = true; wantPlay = false }
                    track.stop()
                    continue
                }
                val mixNow = mix
                for (k in gains.indices) gains[k] = mixNow.gain(order[k])
                StemMix.sum(bufs, gains, out, n * 2)
                track.write(out, 0, n * 2)
            }
        } finally {
            streams.forEach { runCatching { it.release() } }
            runCatching { track.release() }
        }
    }
}
