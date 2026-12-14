// SongScreen.kt: one song as a column of views: Chords, Lyrics, Tab, those with content first; read only.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import rocks.k7.rec.android.LibraryModel
import rocks.k7.rec.store.Song
import rocks.k7.rec.text.LyricsTiming
import rocks.k7.rec.text.SongText

private const val LEAD_SECONDS = 1.0

private enum class SongTab(val label: String) { Chords("Chords"), Lyrics("Lyrics"), Sheets("Sheets"), Tab("Tab"), Info("Info") }

@Composable
fun SongScreen(model: LibraryModel, song: Song, onTakes: () -> Unit, onBack: () -> Unit) {
    val texts = remember(song.id) { model.texts(song.id) }
    var semitones by remember(song.id) { mutableIntStateOf(model.prefs.transpose(song.id)) }
    val sheets = remember(song.id) { model.sheets(song.id) }
    val has = mapOf(SongTab.Chords to texts.hasChords, SongTab.Lyrics to texts.hasLyrics, SongTab.Sheets to sheets.isNotEmpty(), SongTab.Tab to texts.hasTabs, SongTab.Info to true)
    // Tabs with content first, each group in its own order; the song opens on the first.
    val ordered = SongTab.entries.sortedBy { if (has[it] == true) 0 else 1 }
    val audio = remember(song.id) { model.audioFor(song, model.prefs.transpose(song.id)) }
    val context = androidx.compose.ui.platform.LocalContext.current
    val session = remember(audio) { rocks.k7.rec.android.audio.PlaybackSession(context.applicationContext, audio, song.title) }
    DisposableEffect(audio) { onDispose { session.release(); audio.release() } }
    var stemsOpen by remember { mutableStateOf(false) }
    var picked by rememberSaveable(song.id) { mutableStateOf<String?>(null) }
    val current = SongTab.entries.firstOrNull { it.name == picked } ?: ordered.first()

    // On the piano a capo moves the chords instead of being named: they read in the key the recording sounds in.
    val shown = semitones + if (model.piano) song.capo else 0
    val diagramChords = remember(texts, shown) { SongText.diagramChords(texts.chords, texts.lyrics, shown) }
    var chordOpen by remember { mutableStateOf<String?>(null) }
    // The text the song follows: the chords when that tab is open, else the lyrics (docs/app.md).
    val followed = if (current == SongTab.Chords) texts.chords else texts.lyrics
    val timings = remember(followed) { LyricsTiming.byLine(followed) }
    val active = if (audio.available && (audio.playing || audio.positionMs > 0)) LyricsTiming.lineAt(timings, audio.positionMs / 1000.0) else null
    val seekToLine = { line: Int -> SongText.seekTime(line, followed, LEAD_SECONDS)?.let { audio.seek((it * 1000).toInt()) } ; Unit }

    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding()) {
        Row(Modifier.padding(horizontal = 4.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = K7.text) }
            Column(Modifier.weight(1f)) {
                Text(song.title.ifEmpty { "Untitled" }, color = K7.text, style = MaterialTheme.typography.titleLarge)
                if (song.artist.isNotEmpty()) Text(song.artist, color = K7.textSecondary)
            }
            val takeCount = remember(song.id) { model.mirror.takes(song.id).size }
            if (takeCount > 0) Text("Takes ($takeCount)", color = K7.accentSoft, modifier = Modifier.clickable(onClick = onTakes).padding(12.dp))
        }
        Segments(ordered.map { it.label to (has[it] == true) }, current.label) { label ->
            picked = SongTab.entries.first { it.label == label }.name
        }
        if (current == SongTab.Chords || current == SongTab.Tab) {
            Row(
                Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                if (current == SongTab.Chords) Stepper(semitones) {
                    semitones = rocks.k7.rec.android.SongPrefs.fold(it)
                    model.prefs.setTranspose(song.id, semitones)
                    audio.setSemitones(semitones)
                }
                // The text is written for the hand on the capo, so the note stays whatever the shift; the piano has none.
                if (song.capo > 0 && (current == SongTab.Tab || !model.piano)) Text("Capo ${song.capo}", color = K7.accentSoft)
                // Only a wide screen has a column to show; a narrow one opens a chord's shape when it is tapped.
                if (current == SongTab.Chords && diagramChords.isNotEmpty() && LocalConfiguration.current.screenWidthDp >= 600) {
                    androidx.compose.material3.TextButton(onClick = model::toggleDiagrams) {
                        Text(if (model.showDiagrams) "Hide diagrams" else "Show diagrams", color = K7.accentSoft)
                    }
                }
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
            when (current) {
                SongTab.Chords -> if (texts.hasChords) androidx.compose.foundation.layout.BoxWithConstraints(Modifier.fillMaxSize()) {
                    // A wide screen can keep every chord's shape in a column; without it a chord's shape opens when it is tapped.
                    val wide = maxWidth >= 600.dp && diagramChords.isNotEmpty() && model.showDiagrams
                    Row(Modifier.fillMaxSize()) {
                        Box(Modifier.weight(1f)) {
                            ChordsView(texts.chords, shown, active, seekToLine, onChord = if (wide || diagramChords.isEmpty()) null else ({ chordOpen = it }))
                        }
                        if (wide) DiagramColumn(diagramChords, model.piano, model.diagrams, model::choosePiano, Modifier.width(176.dp).padding(end = 16.dp))
                    }
                } else Empty("No chords for this song.")
                SongTab.Lyrics -> if (texts.hasLyrics) LyricsView(texts.lyrics, active, seekToLine) else Empty("No lyrics for this song.")
                SongTab.Sheets -> if (sheets.isNotEmpty()) SheetsView(sheets, semitones) { model.songFile(it.path) } else Empty("No sheets for this song.")
                SongTab.Info -> InfoView(song, remember(song.id) { model.mirror.files(song.id) }, { model.songFile(it.path)?.isFile == true },
                    remember(song.id) { model.mirror.takes(song.id).size }, audio.hasStems, audio.hasInstrumental)
                SongTab.Tab -> if (texts.hasTabs) TabView(texts.tabs) else Empty("No tab for this song.")
            }
        }
        if (audio.available) PlayBar(audio, onStems = if (audio.hasInstrumental || audio.hasStems) ({ stemsOpen = true }) else null)
    }
    if (stemsOpen) StemsSheet(audio) { stemsOpen = false }
    chordOpen?.let { symbol ->
        androidx.compose.ui.window.Dialog(onDismissRequest = { chordOpen = null }) {
            Column(Modifier.clip(RoundedCornerShape(24.dp)).background(K7.surfaceSolid).padding(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                InstrumentSwitch(model.piano, model::choosePiano)
                DiagramCard(symbol, model.piano, model.diagrams, cell = 120)
            }
        }
    }
}

@Composable
private fun Empty(message: String) {
    Text(message, color = K7.textSecondary, modifier = Modifier.padding(16.dp))
}

@Composable
private fun Segments(items: List<Pair<String, Boolean>>, selected: String, onPick: (String) -> Unit) {
    Row(
        Modifier.padding(horizontal = 16.dp).fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(K7.surfaceCard).padding(4.dp),
    ) {
        for ((label, filled) in items) {
            val on = label == selected
            Box(
                Modifier.weight(1f).clip(RoundedCornerShape(18.dp)).background(if (on) K7.accent else androidx.compose.ui.graphics.Color.Transparent)
                    .clickable { onPick(label) }.defaultMinSize(minHeight = 48.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(label, color = if (on) K7.onAccent else if (filled) K7.text else K7.textTertiary)
            }
        }
    }
}

@Composable
private fun Stepper(value: Int, onChange: (Int) -> Unit) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        StepButton("−", "Down a semitone") { onChange(value - 1) }
        Text(
            if (value == 0) "Original key" else if (value > 0) "+$value" else "$value", color = K7.text,
            modifier = Modifier.padding(horizontal = 12.dp),
        )
        StepButton("+", "Up a semitone") { onChange(value + 1) }
    }
}

@Composable
private fun StepButton(glyph: String, description: String, onClick: () -> Unit) {
    IconButton(onClick = onClick, modifier = Modifier.clip(RoundedCornerShape(22.dp)).background(K7.surfaceCard)) {
        Text(glyph, color = K7.text, modifier = Modifier.padding(0.dp), style = MaterialTheme.typography.titleMedium)
    }
}
