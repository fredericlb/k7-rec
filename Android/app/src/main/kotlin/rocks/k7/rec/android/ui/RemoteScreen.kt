// RemoteScreen.kt: drive a take that a K7 records: find or pair a K7, then the button, the clock, the level, the waveform.
// Nothing records here: the microphone, the file and the take stay on the K7 (docs/remote.md).
package rocks.k7.rec.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.android.RemoteModel
import rocks.k7.rec.remote.Phase
import rocks.k7.rec.remote.RestCause
import rocks.k7.rec.text.TakeText

@Composable
fun RemoteScreen(model: RemoteModel, onBack: () -> Unit) {
    DisposableEffect(Unit) {
        model.startDiscovery()
        onDispose { model.close() }
    }
    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding().verticalScroll(rememberScrollState()).padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = K7.text) }
            Text("Remote", color = K7.text, style = MaterialTheme.typography.titleLarge)
        }
        if (model.current == null) Choose(model) else Panel(model)
        model.error?.let { Text(it, color = K7.danger, modifier = Modifier.padding(top = 12.dp)) }
    }
}

@Composable
private fun Choose(model: RemoteModel) {
    var code by rememberSaveable { mutableStateOf("") }
    var address by rememberSaveable { mutableStateOf("") }
    Text(
        "Drive a take that a K7 records. On the K7 open Settings, Remote control, turn it on, and type its code here.",
        color = K7.textSecondary, modifier = Modifier.padding(vertical = 12.dp),
    )
    if (model.paired.isNotEmpty()) {
        Text("Paired K7s", color = K7.textSecondary)
        for (k7 in model.paired) Row(
            Modifier.fillMaxWidth().padding(vertical = 4.dp).clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).clickable { model.connect(k7) }.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(k7.name, color = K7.text, modifier = Modifier.weight(1f))
            Text("Forget", color = K7.accentSoft, modifier = Modifier.clickable { model.forget(k7) }.defaultMinSize(minHeight = 48.dp).padding(8.dp))
        }
    }
    Text("K7s on this network", color = K7.textSecondary, modifier = Modifier.padding(top = 16.dp))
    if (model.found.isEmpty()) Text("None found yet.", color = K7.textTertiary, modifier = Modifier.padding(vertical = 8.dp))
    Field("Code", code, "6 digits") { code = it }
    for (k7 in model.found) Text(
        "Pair with ${k7.name}", color = K7.accentSoft,
        modifier = Modifier.fillMaxWidth().clickable(enabled = !model.busy && code.count { it.isDigit() } == 6) { model.pair(k7.host, k7.port, code, k7.name) }
            .defaultMinSize(minHeight = 48.dp).padding(vertical = 14.dp),
    )
    Text("Or by address", color = K7.textSecondary, modifier = Modifier.padding(top = 16.dp))
    Field("Address", address, "host:port, as the K7 shows it") { address = it }
    val parts = address.trim().split(":")
    val port = parts.getOrNull(1)?.toIntOrNull()
    Text(
        "Pair by address", color = if (port != null && code.count { it.isDigit() } == 6) K7.accentSoft else K7.textTertiary,
        modifier = Modifier.fillMaxWidth().clickable(enabled = !model.busy && port != null && code.count { it.isDigit() } == 6) { model.pair(parts[0], port!!, code) }
            .defaultMinSize(minHeight = 48.dp).padding(vertical = 14.dp),
    )
}

@Composable
private fun Field(label: String, value: String, hint: String, onChange: (String) -> Unit) {
    BasicTextField(
        value = value, onValueChange = onChange, singleLine = true,
        textStyle = TextStyle(color = K7.text, fontSize = 18.sp), cursorBrush = SolidColor(K7.accent),
        modifier = Modifier.semantics { contentDescription = label },
        decorationBox = { inner ->
            Box(Modifier.fillMaxWidth().padding(vertical = 6.dp).clip(RoundedCornerShape(16.dp)).background(K7.surfaceCard).padding(horizontal = 16.dp, vertical = 14.dp)) {
                if (value.isEmpty()) Text(hint, color = K7.textTertiary)
                inner()
            }
        },
    )
}

@Composable
private fun androidx.compose.foundation.layout.ColumnScope.Panel(model: RemoteModel) {
    val k7 = model.current ?: return
    val s = model.state
    var songMenu by rememberSaveable { mutableStateOf(false) }
    var pickedSong by rememberSaveable { mutableStateOf<String?>(null) }
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 12.dp)) {
        Column(Modifier.weight(1f)) {
            Text(k7.name, color = K7.text, style = MaterialTheme.typography.titleMedium)
            Text(if (model.connected) "Connected" else "Looking for the K7…", color = if (model.connected) K7.accentSoft else K7.textTertiary)
        }
        Text("Leave", color = K7.accentSoft, modifier = Modifier.clickable { model.disconnect() }.defaultMinSize(minHeight = 48.dp).padding(12.dp))
    }
    if (s.phase == Phase.Idle) Box {
        val title = model.songs.firstOrNull { it.id == pickedSong }?.title ?: "No song"
        Text(
            "Song: $title", color = K7.text,
            modifier = Modifier.fillMaxWidth().clip(RoundedCornerShape(16.dp)).background(K7.surfaceCard).clickable { songMenu = true }.padding(16.dp),
        )
        DropdownMenu(songMenu, { songMenu = false }) {
            DropdownMenuItem(text = { Text("No song") }, onClick = { pickedSong = null; songMenu = false })
            for (song in model.songs) DropdownMenuItem(text = { Text(song.title.ifEmpty { "Untitled" }) }, onClick = { pickedSong = song.id; songMenu = false })
        }
    } else if (s.songTitle.isNotEmpty()) Text(s.songTitle, color = K7.textSecondary)

    Text(TakeText.clock(s.elapsed), color = K7.text, fontSize = 64.sp, fontFamily = FontFamily.Monospace, modifier = Modifier.padding(top = 16.dp).align(Alignment.CenterHorizontally))
    LinearProgressIndicator(
        progress = { s.level.toFloat().coerceIn(0f, 1f) }, color = K7.accent, trackColor = K7.separator,
        modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp).semantics { contentDescription = "Input level" },
    )
    Live(s.samples)
    Text(
        (if (!model.connected && s.phase != Phase.Idle) "Last seen: " else "") + when {
            s.phase == Phase.Paused && s.pauseCause == RestCause.InputLost -> "Paused: the K7 lost its input."
            s.phase == Phase.Paused && s.pauseCause == RestCause.Interrupted -> "Paused: something interrupted the K7."
            s.phase == Phase.Paused -> "Paused"
            s.phase == Phase.Recording -> "Recording on the K7" + if (s.moments > 0) ", ${s.moments} moments found" else ""
            else -> "Ready"
        },
        color = K7.textSecondary, modifier = Modifier.padding(vertical = 8.dp).align(Alignment.CenterHorizontally),
    )
    s.failure?.takeIf { it != model.error }?.let { Text(it, color = K7.danger) }
    if (model.busy) Text("Waiting for the K7… the first take may ask there for the microphone.", color = K7.textTertiary, modifier = Modifier.padding(bottom = 8.dp))
    Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(24.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        val enabled = model.connected && !model.busy
        when (s.phase) {
            Phase.Idle -> Round("Record", K7.record, enabled, 88) { model.record(pickedSong) }
            Phase.Recording -> { Round("Pause", K7.surfaceSolid, enabled, 64) { model.pause() }; Round("Stop", K7.record, enabled, 88) { model.stop() } }
            Phase.Paused -> { Round("Resume", K7.accent, enabled, 64) { model.resume() }; Round("Stop", K7.record, enabled, 88) { model.stop() } }
        }
    }
    model.fetching?.let { Text(it, color = K7.accentSoft, modifier = Modifier.padding(top = 16.dp)) }
        ?: model.brought.lastOrNull()?.let { Text("\"$it\" is on this phone too: open Takes.", color = K7.accentSoft, modifier = Modifier.padding(top = 16.dp)) }
        ?: model.lastTake?.let { Text("Saved on the K7.", color = K7.accentSoft, modifier = Modifier.padding(top = 16.dp)) }
    if (s.phase == Phase.Idle && model.connected) Text(
        "Fetch the K7's takes", color = if (model.fetching == null) K7.accentSoft else K7.textTertiary,
        modifier = Modifier.fillMaxWidth().clickable(enabled = model.fetching == null) { model.fetchMissing() }.defaultMinSize(minHeight = 48.dp).padding(top = 12.dp, bottom = 12.dp),
    )
}

@Composable
private fun Round(label: String, color: Color, enabled: Boolean, size: Int, onClick: () -> Unit) {
    Box(
        Modifier.size(size.dp).clip(CircleShape).background(if (enabled) color else K7.surfaceCard).clickable(enabled = enabled, onClick = onClick)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) { Text(label, color = if (enabled) K7.text else K7.textTertiary, fontSize = if (size > 70) 16.sp else 13.sp) }
}

/** The last seconds of the take as bars, the K7's own levelled samples. */
@Composable
private fun Live(samples: List<Float>) {
    Canvas(Modifier.fillMaxWidth().height(96.dp).clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).semantics { contentDescription = "Live waveform" }) {
        if (samples.isEmpty()) return@Canvas
        val step = 4 * density
        val bars = maxOf(1, (size.width / step).toInt())
        for (i in 0 until bars) {
            val level = samples[minOf(samples.size - 1, i * samples.size / bars)].coerceIn(0f, 1f)
            val h = maxOf(2 * density, level * size.height)
            drawRoundRect(K7.accentSoft, Offset(i * step + density, (size.height - h) / 2), Size(2.5f * density, h), CornerRadius(density))
        }
    }
}
