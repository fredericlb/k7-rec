// ScoreSheet.kt: a MusicXML sheet drawn by Verovio, with floating controls: play, part, transpose, zoom (docs/score.md).
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withContext
import rocks.k7.rec.android.ScoreEngine
import rocks.k7.rec.text.MusicXml
import rocks.k7.rec.text.ScoreView.TRANSPOSE_MAX
import rocks.k7.rec.text.ScoreView.TRANSPOSE_MIN
import rocks.k7.rec.text.ScoreView.formatTranspose
import rocks.k7.rec.text.ScoreView.openingScale
import rocks.k7.rec.text.ScoreView.zoomStep
import java.io.File

@Composable
fun ScoreSheet(file: File) {
    val context = LocalContext.current
    val engine = remember(file) { ScoreEngine(context) }
    DisposableEffect(engine) { onDispose { engine.destroy() } }
    var whole by remember(file) { mutableStateOf<String?>(null) }
    var parts by remember(file) { mutableStateOf<List<MusicXml.Part>>(emptyList()) }
    var part by remember(file) { mutableStateOf<Int?>(null) }
    var transpose by remember(file) { mutableIntStateOf(0) }
    var scale by remember(file) { mutableDoubleStateOf(0.0) }
    var readFailure by remember(file) { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }

    LaunchedEffect(file) {
        withContext(Dispatchers.IO) { runCatching { MusicXml.text(file.readBytes()) } }
            .onSuccess { whole = it; parts = MusicXml.parts(it) }
            .onFailure { readFailure = it.message ?: "This score cannot be read." }
    }
    LaunchedEffect(engine.ready, whole, part, transpose, scale) {
        val text = whole
        if (engine.ready && text != null && scale > 0) {
            val shown = part?.let { MusicXml.keepPart(text, it) } ?: text
            engine.engrave(text, shown, transpose, scale)
        }
    }
    LaunchedEffect(engine.playing) {
        if (!engine.playing) { engine.clearLight(); return@LaunchedEffect }
        while (isActive) { engine.light(); delay(33) }
    }

    BoxWithConstraints(Modifier.fillMaxSize()) {
        if (scale == 0.0) scale = openingScale(maxWidth.value)
        AndroidView(factory = { engine.webView }, modifier = Modifier.fillMaxSize())
        val failure = readFailure ?: engine.failure
        if (failure != null) {
            Text(failure, color = K7.textSecondary, modifier = Modifier.background(K7.ground).fillMaxSize().padding(16.dp))
        } else if (!engine.drawn) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator(color = K7.accent) }
        }
        if (failure == null) Row(
            Modifier.align(Alignment.BottomEnd).padding(12.dp).clip(RoundedCornerShape(24.dp)).background(K7.surfaceSolid)
                .padding(horizontal = 6.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ScoreButton(if (engine.playing) "❚❚" else "▶", if (engine.playing) "Pause score" else "Play score", engine.hasMidi) { engine.toggle() }
            if (parts.size > 1) Box {
                ScoreButton("Part", "Part", true) { menu = true }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(text = { Text("All") }, onClick = { part = null; menu = false })
                    parts.forEachIndexed { i, p -> DropdownMenuItem(text = { Text(p.name) }, onClick = { part = i; menu = false }) }
                }
            }
            ScoreButton("−", "Transpose down", true) { transpose = maxOf(transpose - 1, TRANSPOSE_MIN) }
            Text(formatTranspose(transpose), color = K7.text, modifier = Modifier.padding(horizontal = 4.dp))
            ScoreButton("+", "Transpose up", true) { transpose = minOf(transpose + 1, TRANSPOSE_MAX) }
            ScoreButton("A−", "Zoom out", true) { scale = zoomStep(scale, -1) }
            ScoreButton("A+", "Zoom in", true) { scale = zoomStep(scale, 1) }
        }
    }
}

@Composable
private fun ScoreButton(label: String, description: String, enabled: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.clip(RoundedCornerShape(20.dp)).let { if (enabled) it.clickable(onClickLabel = description, onClick = onClick) else it }
            .defaultMinSize(minWidth = 48.dp, minHeight = 48.dp).padding(horizontal = 10.dp),
        contentAlignment = Alignment.Center,
    ) { Text(label, color = if (enabled) K7.text else K7.textTertiary) }
}
