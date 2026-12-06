// StemsSheet.kt: what the song plays (the song, its instrumental, its stems) and, for the stems, a mute, a solo and a level each.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.android.audio.AudioSource
import rocks.k7.rec.android.audio.SongAudio
import rocks.k7.rec.text.Stem

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun StemsSheet(audio: SongAudio, onClose: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onClose, containerColor = K7.surfaceSolid) {
        Column(Modifier.padding(horizontal = 16.dp).padding(bottom = 24.dp)) {
            Text("Playing", color = K7.textSecondary)
            Row(Modifier.padding(vertical = 8.dp).fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(K7.surfaceCard).padding(4.dp)) {
                for (s in AudioSource.entries) {
                    val has = when (s) { AudioSource.Song -> audio.hasSong; AudioSource.Instrumental -> audio.hasInstrumental; AudioSource.Stems -> audio.hasStems }
                    if (!has) continue
                    val on = audio.source == s
                    Box(
                        Modifier.weight(1f).clip(RoundedCornerShape(18.dp)).background(if (on) K7.accent else androidx.compose.ui.graphics.Color.Transparent)
                            .clickable { audio.choose(s) }.padding(vertical = 10.dp),
                        contentAlignment = Alignment.Center,
                    ) { Text(s.label, color = if (on) K7.onAccent else K7.text, maxLines = 1, softWrap = false, fontSize = 14.sp) }
                }
            }
            audio.failure?.let { Text(it, color = K7.danger) }
            if (audio.source == AudioSource.Stems) for (stem in Stem.entries) {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 8.dp)) {
                    Text(stem.title, color = K7.text, modifier = Modifier.weight(1f))
                    Toggle("M", "Mute ${stem.title}", stem in audio.mix.muted) { audio.updateMix(audio.mix.toggleMute(stem)) }
                    Toggle("S", "Solo ${stem.title}", stem in audio.mix.solo) { audio.updateMix(audio.mix.toggleSolo(stem)) }
                }
                Slider(
                    value = audio.mix.level(stem), onValueChange = { audio.updateMix(audio.mix.withLevel(stem, it)) },
                    colors = SliderDefaults.colors(thumbColor = K7.accent, activeTrackColor = K7.accent, inactiveTrackColor = K7.separator),
                    modifier = Modifier.semantics { contentDescription = "${stem.title} level" },
                )
            }
        }
    }
}

@Composable
private fun Toggle(letter: String, description: String, on: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.padding(start = 8.dp).clip(RoundedCornerShape(14.dp)).background(if (on) K7.accent else K7.surfaceCard).clickable(onClick = onClick)
            .semantics { contentDescription = description }.defaultMinSize(minWidth = 48.dp, minHeight = 48.dp).padding(horizontal = 16.dp),
        contentAlignment = Alignment.Center,
    ) { Text(letter, color = if (on) K7.onAccent else K7.text) }
}
