// PlayBar.kt: play and pause, the position, and the way into the stems sheet; shown when the song has audio.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.layout.Box
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import rocks.k7.rec.android.audio.SongAudio

fun clock(ms: Int): String = "%d:%02d".format(ms / 60000, ms / 1000 % 60)

@Composable
fun PlayBar(audio: SongAudio, onStems: (() -> Unit)?) {
    LaunchedEffect(audio) { while (true) { audio.refresh(); delay(100) } }
    var scrub by remember { mutableStateOf<Float?>(null) }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp, vertical = 8.dp).clip(RoundedCornerShape(28.dp)).background(K7.surfaceSolid).padding(horizontal = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier.size(44.dp).clip(CircleShape).background(K7.accent).clickable { audio.toggle() }
                .semantics { contentDescription = if (audio.playing) "Pause" else "Play" },
            contentAlignment = Alignment.Center,
        ) { Text(if (audio.playing) "❚❚" else "▶", color = K7.onAccent) }
        Slider(
            value = scrub ?: audio.positionMs.toFloat(),
            onValueChange = { scrub = it },
            onValueChangeFinished = { scrub?.let { audio.seek(it.toInt()) }; scrub = null },
            valueRange = 0f..maxOf(audio.durationMs, 1).toFloat(),
            colors = SliderDefaults.colors(thumbColor = K7.accent, activeTrackColor = K7.accent, inactiveTrackColor = K7.separator),
            modifier = Modifier.weight(1f).padding(horizontal = 8.dp).semantics { contentDescription = "Position" },
        )
        Text("${clock(audio.positionMs)} / ${clock(audio.durationMs)}", color = K7.textSecondary)
        if (onStems != null) Text("Mix", color = K7.accentSoft, modifier = Modifier.clickable(onClick = onStems).defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 12.dp))
    }
}
