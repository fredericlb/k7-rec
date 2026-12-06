// ScoreEngine.kt: the score page in a WebView (Verovio engraves), and the score's MIDI through the platform synth.
// What a reader gets wrong: the page speaks through one door, `K7Bridge.post`, and JS may call it from any thread.
package rocks.k7.rec.android

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Color
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import rocks.k7.rec.store.Json
import rocks.k7.rec.store.Row
import java.io.File

class ScoreEngine(private val context: Context) {
    var ready by mutableStateOf(false)
        private set
    var drawn by mutableStateOf(false)
        private set
    var hasMidi by mutableStateOf(false)
        private set
    var failure by mutableStateOf<String?>(null)
        private set
    var playing by mutableStateOf(false)
        private set

    private val main = Handler(Looper.getMainLooper())
    private var player: MediaPlayer? = null

    @SuppressLint("SetJavaScriptEnabled")
    val webView = WebView(context).apply {
        settings.javaScriptEnabled = true
        settings.allowFileAccess = true
        setBackgroundColor(Color.parseColor("#1C1C1E"))
        addJavascriptInterface(Bridge(), "K7Bridge")
        webViewClient = object : WebViewClient() {
            // Once the document exists: before that there is no root element to take the class.
            override fun onPageFinished(view: WebView, url: String?) {
                view.evaluateJavascript("document.documentElement.classList.add('dark')", null)
            }
        }
        loadUrl("file:///android_asset/score/score.html")
    }

    private inner class Bridge {
        @JavascriptInterface
        fun post(json: String) { main.post { handle(Row.parse(json)) } }
    }

    private fun handle(msg: Row) {
        when (msg.string("type")) {
            "ready" -> ready = true
            "engraved" -> {
                drawn = true
                failure = null
                runCatching { load(Base64.decode(msg.string("midi"), Base64.DEFAULT)) }.onFailure { failure = it.message }
            }
            "seek" -> seek(msg.double("ms").toInt())
            "error" -> { drawn = true; failure = msg.string("message").ifEmpty { "Verovio could not read this score." } }
        }
    }

    /** Draws `shown`, with the whole score loaded first so the MIDI keeps every part (docs/score.md). */
    fun engrave(whole: String, shown: String, transpose: Int, scale: Double) {
        drawn = false
        webView.evaluateJavascript(
            "k7.engrave(" + Json.write(mapOf("whole" to whole, "shown" to shown, "transpose" to transpose, "scale" to scale)) + ")", null,
        )
    }

    fun redraw(scale: Double) { if (ready) webView.evaluateJavascript("k7.redraw($scale)", null) }
    fun light() { if (ready) player?.let { webView.evaluateJavascript("k7.light(${it.currentPosition})", null) } }
    fun clearLight() { if (ready) webView.evaluateJavascript("k7.clear()", null) }

    // MARK: the MIDI

    private fun load(midi: ByteArray) {
        val at = player?.currentPosition ?: 0
        val was = playing
        release()
        val file = File(context.cacheDir, "score.mid").apply { writeBytes(midi) }
        val next = MediaPlayer().apply {
            setDataSource(file.path)
            prepare()
            setOnCompletionListener { playing = false }
        }
        next.seekTo(minOf(at, next.duration))
        player = next
        hasMidi = true
        if (was) { next.start(); playing = true }
    }

    fun toggle() {
        val p = player ?: return
        if (p.isPlaying) { p.pause(); playing = false } else {
            if (p.currentPosition >= p.duration - 50) p.seekTo(0)
            p.start(); playing = true
        }
    }

    private fun seek(ms: Int) { player?.let { it.seekTo(ms.coerceIn(0, it.duration)) } }

    private fun release() {
        player?.release()
        player = null
        playing = false
    }

    fun destroy() {
        release()
        webView.removeJavascriptInterface("K7Bridge")
        webView.destroy()
    }
}
