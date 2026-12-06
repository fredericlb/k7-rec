// TakesScreen.kt: the iPhone's takes, newest first, and one take: its waveform, its highlights and its markers; read only.
// What a reader gets wrong: nothing here records, renames, deletes or detects; a take that has not arrived cannot play yet.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import rocks.k7.rec.android.LibraryModel
import rocks.k7.rec.android.audio.TakeAudio
import rocks.k7.rec.store.Take
import rocks.k7.rec.text.TakeText
import java.text.DateFormat
import java.util.Date

private fun dateOf(take: Take): String = DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date((take.createdAt * 1000).toLong()))

@Composable
fun TakesScreen(model: LibraryModel, songId: String?, onOpen: (Take) -> Unit, onBack: () -> Unit) {
    val takes = remember(model.songs, songId) { model.mirror.takes(songId) }
    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding()) {
        Row(Modifier.padding(horizontal = 4.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = K7.text) }
            Text(songId?.let { model.mirror.song(it)?.title?.let { t -> "Takes of $t" } } ?: "Takes", color = K7.text, style = MaterialTheme.typography.headlineMedium)
        }
        if (takes.isEmpty()) Text("No takes yet. Takes recorded on your iPhone arrive with the next Send to Android.", color = K7.textSecondary, modifier = Modifier.padding(16.dp))
        else LazyColumn(contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            items(takes, key = { it.id }) { take ->
                Row(
                    Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).clickable { onOpen(take) }.padding(16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Column(Modifier.weight(1f)) {
                        Text(take.title.ifEmpty { "Take" }, color = K7.text)
                        Text(dateOf(take), color = K7.textSecondary)
                    }
                    Text(TakeText.clock(take.duration), color = K7.textSecondary)
                }
            }
        }
    }
}

@Composable
fun TakeScreen(model: LibraryModel, take: Take, onBack: () -> Unit) {
    val file = remember(take.id) { model.takeFile(take.audioPath)?.takeIf { it.isFile } }
    val audio = remember(take.id) { file?.let { runCatching { TakeAudio(it) }.getOrNull() } }
    DisposableEffect(audio) { onDispose { audio?.release() } }
    val moments = remember(take.id) { model.mirror.moments(take.audioPath) }
    val pins = remember(take.id) { model.mirror.markers(take.audioPath).filter { it.momentId.isEmpty() } }
    if (audio != null) LaunchedEffect(audio) { while (true) { audio.refresh(); delay(100) } }
    val duration = if (take.duration > 0) take.duration else (audio?.durationMs ?: 0) / 1000.0

    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding()) {
        Row(Modifier.padding(horizontal = 4.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = K7.text) }
            Column {
                Text(take.title.ifEmpty { "Take" }, color = K7.text, style = MaterialTheme.typography.titleLarge)
                Text(dateOf(take), color = K7.textSecondary)
            }
        }
        LazyColumn(contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item {
                Waveform(take.envelope, duration, audio?.positionMs ?: 0, moments.map { it.startSec..it.endSec }, pins.map { it.atSec }) { audio?.seek((it * 1000).toInt()) }
            }
            item {
                Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 8.dp)) {
                    Box(
                        Modifier.size(52.dp).clip(CircleShape).background(if (audio != null) K7.accent else K7.surfaceCard).clickable(enabled = audio != null) { audio?.toggle() }
                            .semantics { contentDescription = if (audio?.playing == true && audio.span == null) "Pause" else "Play" },
                        contentAlignment = Alignment.Center,
                    ) { Text(if (audio?.playing == true && audio.span == null) "❚❚" else "▶", color = K7.onAccent) }
                    Text(TakeText.clock(duration), color = K7.text, style = MaterialTheme.typography.titleLarge, modifier = Modifier.padding(start = 16.dp))
                }
                if (audio == null) Text("This take has not arrived yet.", color = K7.textSecondary)
            }
            if (moments.isNotEmpty()) {
                item { Text("Highlights", color = K7.textSecondary, modifier = Modifier.padding(top = 8.dp)) }
                items(moments, key = { it.id }) { m ->
                    val on = audio?.span == (m.startSec * 1000).toInt()..(m.endSec * 1000).toInt() && audio.playing
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(if (on) K7.highlight.copy(alpha = 0.16f) else K7.surfaceCard)
                            .clickable(enabled = audio != null) { audio?.toggleSpan((m.startSec * 1000).toInt(), (m.endSec * 1000).toInt()) }.padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Box(Modifier.size(width = 8.dp, height = 30.dp).clip(RoundedCornerShape(4.dp)).background(K7.highlight))
                        Column(Modifier.weight(1f).padding(start = 14.dp)) {
                            Text(TakeText.highlightTitle(m.text, m.startSec), color = K7.text)
                            Text("${TakeText.clock(m.startSec)} – ${TakeText.clock(m.endSec)}", color = K7.textSecondary)
                        }
                        Text(TakeText.clock(m.endSec - m.startSec), color = K7.textSecondary)
                    }
                }
            }
            if (pins.isNotEmpty()) {
                item { Text("Markers", color = K7.textSecondary, modifier = Modifier.padding(top = 8.dp)) }
                items(pins, key = { it.id }) { p ->
                    Row(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).clickable(enabled = audio != null) { audio?.seek((p.atSec * 1000).toInt()) }.padding(16.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text("▸", color = K7.accentSoft)
                        Text(TakeText.markerNote(p.comment), color = K7.text, modifier = Modifier.weight(1f).padding(start = 12.dp))
                        Text(TakeText.clock(p.atSec), color = K7.textSecondary)
                    }
                }
            }
        }
    }
}

/** The envelope as bars, the highlights as lit spans, the markers as ticks, the playhead white; a tap or a drag seeks. */
@Composable
private fun Waveform(samples: List<Float>, duration: Double, positionMs: Int, highlights: List<ClosedFloatingPointRange<Double>>, pins: List<Double>, onSeek: (Double) -> Unit) {
    Canvas(
        Modifier.fillMaxWidth().height(140.dp).clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard)
            .semantics { contentDescription = "Position" }
            .pointerInput(duration) { detectTapGestures { if (duration > 0) onSeek((it.x / size.width).coerceIn(0f, 1f) * duration) } }
            .pointerInput(duration) { detectHorizontalDragGestures { change, _ -> if (duration > 0) onSeek((change.position.x / size.width).coerceIn(0f, 1f) * duration) } },
    ) {
        val step = 5 * density
        val bars = maxOf(1, (size.width / step).toInt())
        fun x(t: Double) = if (duration > 0) (t / duration).toFloat().coerceIn(0f, 1f) * size.width else 0f
        for (r in highlights) drawRect(K7.highlight.copy(alpha = 0.16f), Offset(x(r.start), 0f), Size(maxOf(12 * density, x(r.endInclusive) - x(r.start)), size.height))
        for ((i, level) in TakeText.peaks(samples, bars).withIndex()) {
            val h = maxOf(2 * density, level.coerceIn(0f, 1f) * size.height)
            drawRoundRect(K7.accentSoft, Offset(i * step + density, (size.height - h) / 2), Size(3 * density, h), CornerRadius(1.5f * density))
        }
        for (t in pins) drawLine(K7.accent, Offset(x(t), 0f), Offset(x(t), size.height), 2 * density)
        drawLine(K7.text, Offset(x(positionMs / 1000.0), 0f), Offset(x(positionMs / 1000.0), size.height), 2 * density)
    }
}
