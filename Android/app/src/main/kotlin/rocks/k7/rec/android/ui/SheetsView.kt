// SheetsView.kt: a song's sheets as chips in the record's order, the picked one shown by its kind: image, PDF or score.
// What a reader gets wrong: a sheet that has not arrived yet is shown as pending, never as an error.
package rocks.k7.rec.android.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import rocks.k7.rec.store.SongFile
import rocks.k7.rec.text.ScoreView.zoomStep
import rocks.k7.rec.text.SheetKind
import java.io.File

@Composable
fun SheetsView(sheets: List<SongFile>, transpose: Int, fileOf: (SongFile) -> File?) {
    var picked by rememberSaveable(sheets.map { it.id }) { mutableStateOf<String?>(null) }
    val sheet = sheets.firstOrNull { it.id == picked } ?: sheets.firstOrNull() ?: return
    Column(Modifier.fillMaxSize()) {
        if (sheets.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 6.dp)) {
            for (s in sheets) {
                val on = s.id == sheet.id
                Box(
                    Modifier.padding(end = 8.dp).clip(RoundedCornerShape(18.dp)).background(if (on) K7.accent else K7.surfaceCard)
                        .clickable { picked = s.id }.defaultMinSize(minHeight = 48.dp).wrapContentHeight(Alignment.CenterVertically).padding(horizontal = 14.dp),
                ) { Text(s.name.ifEmpty { "Sheet" }, color = if (on) K7.onAccent else K7.text) }
            }
        }
        val file = fileOf(sheet)?.takeIf { it.isFile }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            if (file == null) Text("This sheet has not arrived yet.", color = K7.textSecondary, modifier = Modifier.padding(16.dp))
            else when (SheetKind.of(sheet.name.ifEmpty { sheet.path })) {
                SheetKind.Pdf -> PdfSheet(file)
                SheetKind.Score -> ScoreSheet(file, transpose)
                SheetKind.Image -> ImageSheet(file)
            }
        }
    }
}

/** An image that pinches and pans; it is read at most 2048 pixels on its long side. */
@Composable
private fun ImageSheet(file: File) {
    val bitmap by produceState<Bitmap?>(null, file) { value = withContext(Dispatchers.IO) { decode(file, 2048) } }
    var zoom by remember(file) { mutableFloatStateOf(1f) }
    var pan by remember(file) { mutableStateOf(androidx.compose.ui.geometry.Offset.Zero) }
    val shown = bitmap
    if (shown == null) Text("Opening…", color = K7.textSecondary, modifier = Modifier.padding(16.dp)) else
        Image(
            shown.asImageBitmap(), contentDescription = "Sheet", contentScale = ContentScale.Fit,
            modifier = Modifier.fillMaxSize().pointerInput(file) {
                detectTransformGestures { _, p, z, _ ->
                    zoom = (zoom * z).coerceIn(1f, 6f)
                    pan = if (zoom == 1f) androidx.compose.ui.geometry.Offset.Zero else pan + p
                }
            }.graphicsLayer { scaleX = zoom; scaleY = zoom; translationX = pan.x; translationY = pan.y },
        )
}

private fun decode(file: File, longSide: Int): Bitmap? {
    val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
    BitmapFactory.decodeFile(file.path, bounds)
    var sample = 1
    while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= longSide) sample *= 2
    return BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = sample })
}

/** A PDF as one column of pages fitted to the width; the zoom steps widen them and the column scrolls sideways. */
@Composable
private fun PdfSheet(file: File) {
    val renderer = remember(file) { runCatching { PdfRenderer(ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)) }.getOrNull() }
    DisposableEffect(renderer) { onDispose { renderer?.close() } }
    if (renderer == null) { Text("This PDF cannot be opened.", color = K7.textSecondary, modifier = Modifier.padding(16.dp)); return }
    // PdfRenderer holds one page open at a time.
    val gate = remember(renderer) { Mutex() }
    var zoom by remember(file) { mutableDoubleStateOf(1.0) }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val density = LocalDensity.current
        val widthDp = maxWidth * zoom.toFloat()
        val widthPx = with(density) { widthDp.roundToPx() }
        Row(Modifier.fillMaxSize().horizontalScroll(rememberScrollState())) {
            LazyColumn(Modifier.width(widthDp)) {
                items((0 until renderer.pageCount).toList()) { index ->
                    val page by produceState<Bitmap?>(null, index, widthPx) {
                        value = withContext(Dispatchers.IO) {
                            gate.withLock {
                                renderer.openPage(index).use { p ->
                                    val h = (widthPx.toLong() * p.height / p.width).toInt()
                                    Bitmap.createBitmap(widthPx, h, Bitmap.Config.ARGB_8888).also {
                                        it.eraseColor(android.graphics.Color.WHITE)
                                        p.render(it, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    }
                                }
                            }
                        }
                    }
                    val bmp = page
                    if (bmp != null) Image(bmp.asImageBitmap(), "Page ${index + 1}", Modifier.fillMaxWidth().padding(bottom = 6.dp), contentScale = ContentScale.FillWidth)
                    else Box(Modifier.fillMaxWidth().padding(bottom = 6.dp).background(K7.surfaceCard).padding(80.dp))
                }
            }
        }
        Row(
            Modifier.align(Alignment.BottomEnd).padding(12.dp).clip(RoundedCornerShape(24.dp)).background(K7.surfaceSolid).padding(horizontal = 6.dp),
        ) {
            for ((label, dir) in listOf("A−" to -1, "A+" to 1)) {
                Box(Modifier.clip(RoundedCornerShape(20.dp)).clickable { zoom = zoomStep(zoom, dir).coerceAtLeast(1.0) }.defaultMinSize(minWidth = 48.dp, minHeight = 48.dp).padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                    Text(label, color = K7.text)
                }
            }
        }
    }
}
