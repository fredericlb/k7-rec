// InfoView.kt: what the song is, as the iPhone sent it: title, artist, tags, capo, and which of its files are here.
// Read only; a file that has not arrived yet is counted as missing, never as an error.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import rocks.k7.rec.store.Song
import rocks.k7.rec.store.SongFile
import rocks.k7.rec.store.SongFileKind

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun InfoView(song: Song, files: List<SongFile>, here: (SongFile) -> Boolean, takes: Int, stems: Boolean, instrumental: Boolean) {
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Card {
            Line("Title", song.title.ifEmpty { "Untitled" })
            if (song.artist.isNotEmpty()) Line("Artist", song.artist)
            Line("Capo", if (song.capo == 0) "None" else "Fret ${song.capo}")
            if (song.favorite) Line("Favourite", "Yes")
        }
        if (song.tags.isNotEmpty()) FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            for (t in song.tags) Text(t, color = K7.accentSoft, modifier = Modifier.clip(RoundedCornerShape(14.dp)).background(K7.surfaceCard).padding(horizontal = 12.dp, vertical = 6.dp))
        }
        Card {
            for ((label, kind) in listOf("Chords" to SongFileKind.Chords, "Lyrics" to SongFileKind.Lyrics, "Tab" to SongFileKind.Tabs, "Sheets" to SongFileKind.Sheet, "Audio" to SongFileKind.Audio)) {
                val all = files.filter { it.kind == kind }
                if (all.isEmpty()) continue
                val have = all.count(here)
                Line(label, if (have == all.size) (if (all.size == 1) "Here" else "$have here") else "$have of ${all.size} here")
            }
            if (stems || instrumental) Line("Stems", if (stems) "Four stems" + if (instrumental) " and an instrumental" else "" else "Instrumental only")
            Line("Takes", if (takes == 0) "None" else "$takes")
        }
    }
}

@Composable
private fun Card(content: @Composable () -> Unit) {
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(K7.surfaceCard).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) { content() }
}

@Composable
private fun Line(label: String, value: String) {
    Row(Modifier.fillMaxWidth()) {
        Text(label, color = K7.textSecondary, modifier = Modifier.weight(1f))
        Text(value, color = K7.text)
    }
}
