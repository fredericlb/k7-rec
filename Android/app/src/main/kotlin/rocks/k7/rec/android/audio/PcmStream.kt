// PcmStream.kt: one audio file decoded on demand to 16-bit stereo, so four stems play without holding a song in memory.
// What a reader gets wrong: a seek lands on the nearest AAC frame, about 23 ms, and `read` returns fewer frames only at the end.
package rocks.k7.rec.android.audio

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.io.IOException
import java.nio.ByteOrder

class PcmStream(file: File) {
    private val extractor = MediaExtractor()
    private val codec: MediaCodec
    var sampleRate: Int
        private set
    private var channels: Int
    val durationUs: Long

    private var pending = ShortArray(0)
    private var pendingPos = 0
    private var pendingLen = 0
    private var eosIn = false
    private var eosOut = false

    init {
        extractor.setDataSource(file.path)
        val index = (0 until extractor.trackCount).firstOrNull { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
            ?: throw IOException("no audio track in ${file.name}")
        extractor.selectTrack(index)
        val format = extractor.getTrackFormat(index)
        sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) format.getLong(MediaFormat.KEY_DURATION) else 0L
        codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        codec.configure(format, null, null, 0)
        codec.start()
    }

    /** Up to `frames` stereo frames into `out` (interleaved); fewer, or 0, only once the file has ended. */
    fun read(out: ShortArray, frames: Int): Int {
        var got = 0
        while (got < frames) {
            if (pendingPos >= pendingLen && !fill()) break
            val left = (pendingLen - pendingPos) / channels
            val n = minOf(left, frames - got)
            for (i in 0 until n) {
                val at = pendingPos + i * channels
                out[(got + i) * 2] = pending[at]
                out[(got + i) * 2 + 1] = if (channels > 1) pending[at + 1] else pending[at]
            }
            pendingPos += n * channels
            got += n
        }
        return got
    }

    fun seekTo(us: Long) {
        extractor.seekTo(us.coerceAtLeast(0), MediaExtractor.SEEK_TO_CLOSEST_SYNC)
        codec.flush()
        eosIn = false
        eosOut = false
        pendingPos = 0
        pendingLen = 0
    }

    /** Decodes the next block into `pending`; false when the file has ended. */
    private fun fill(): Boolean {
        if (eosOut) return false
        val info = MediaCodec.BufferInfo()
        repeat(2000) {
            if (!eosIn) {
                val i = codec.dequeueInputBuffer(2_000)
                if (i >= 0) {
                    val buffer = codec.getInputBuffer(i)!!
                    val n = extractor.readSampleData(buffer, 0)
                    if (n < 0) {
                        codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        eosIn = true
                    } else {
                        codec.queueInputBuffer(i, 0, n, extractor.sampleTime, 0)
                        extractor.advance()
                    }
                }
            }
            val o = codec.dequeueOutputBuffer(info, 2_000)
            if (o >= 0) {
                val shorts = info.size / 2
                if (shorts > 0) {
                    if (pending.size < shorts) pending = ShortArray(shorts)
                    codec.getOutputBuffer(o)!!.apply { position(info.offset); limit(info.offset + info.size) }
                        .order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(pending, 0, shorts)
                    pendingPos = 0
                    pendingLen = shorts
                }
                codec.releaseOutputBuffer(o, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) eosOut = true
                if (shorts > 0) return true
                if (eosOut) return false
            } else if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                val f = codec.outputFormat
                channels = f.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                sampleRate = f.getInteger(MediaFormat.KEY_SAMPLE_RATE)
            }
        }
        return false
    }

    fun release() {
        runCatching { codec.stop() }
        codec.release()
        extractor.release()
    }
}
