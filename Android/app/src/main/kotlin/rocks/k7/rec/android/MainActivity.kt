// MainActivity.kt: the single activity; it hosts the Compose tree over the library model.
package rocks.k7.rec.android

import android.graphics.Color
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import rocks.k7.rec.android.ui.K7Theme
import rocks.k7.rec.android.ui.ReceiveScreen
import rocks.k7.rec.android.ui.RemoteScreen
import rocks.k7.rec.android.ui.SongScreen
import rocks.k7.rec.android.ui.TakeScreen
import rocks.k7.rec.android.ui.TakesScreen
import rocks.k7.rec.android.ui.SongsScreen

class MainActivity : ComponentActivity() {
    private lateinit var model: LibraryModel
    private lateinit var receiver: Receiver
    private lateinit var remote: RemoteModel

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        model = LibraryModel(applicationContext)
        receiver = Receiver(applicationContext, model)
        remote = RemoteModel(applicationContext, model)
        DebugSeed.run(model)
        setContent {
            K7Theme {
                // One place says where the reader is: songs, takes, receive, "song:<id>" or "take:<id>".
                var at by rememberSaveable { mutableStateOf("songs") }
                val song = if (at.startsWith("song:")) model.mirror.song(at.removePrefix("song:")) else null
                val take = if (at.startsWith("take:")) model.mirror.takes().firstOrNull { it.id == at.removePrefix("take:") } else null
                // "takes" lists every take, "takes:<songId>" those of one song; a take opened from either returns to it.
                var from by rememberSaveable { mutableStateOf("takes") }
                BackHandler(enabled = at != "songs") { at = if (take != null) from else if (at.startsWith("takes:")) "song:${at.removePrefix("takes:")}" else "songs" }
                when {
                    at == "receive" -> ReceiveScreen(receiver) { at = "songs" }
                    at == "remote" -> RemoteScreen(remote) { at = "songs" }
                    take != null -> TakeScreen(model, take) { at = from }
                    at.startsWith("takes") -> {
                        val only = at.removePrefix("takes").removePrefix(":").ifEmpty { null }
                        TakesScreen(model, only, onOpen = { from = at; at = "take:${it.id}" }) { at = if (only != null) "song:$only" else "songs" }
                    }
                    song != null -> SongScreen(model, song, onTakes = { at = "takes:${song.id}" }) { at = "songs" }
                    else -> SongsScreen(model.songs, onTakes = { at = "takes" }, onRemote = { at = "remote" }, onReceive = { at = "receive" }) { at = "song:${it.id}" }
                }
            }
        }
    }
}
