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
import rocks.k7.rec.android.ui.SongScreen
import rocks.k7.rec.android.ui.SongsScreen

class MainActivity : ComponentActivity() {
    private lateinit var model: LibraryModel
    private lateinit var receiver: Receiver

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(SystemBarStyle.dark(Color.TRANSPARENT), SystemBarStyle.dark(Color.TRANSPARENT))
        model = LibraryModel(applicationContext)
        receiver = Receiver(applicationContext, model)
        DebugSeed.run(model)
        setContent {
            K7Theme {
                var open by rememberSaveable { mutableStateOf<String?>(null) }
                var receiving by rememberSaveable { mutableStateOf(false) }
                val song = open?.let { model.mirror.song(it) }
                BackHandler(enabled = song != null || receiving) { if (receiving) receiving = false else open = null }
                when {
                    receiving -> ReceiveScreen(receiver) { receiving = false }
                    song == null -> SongsScreen(model.songs, onReceive = { receiving = true }) { open = it.id }
                    else -> SongScreen(model, song) { open = null }
                }
            }
        }
    }
}
