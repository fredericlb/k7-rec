// TextViews.kt: the chords view (monospace, scrolled sideways, never wrapped) and the lyrics view (the words).
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withLink
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.text.LyricsTiming
import rocks.k7.rec.text.ParsedLine
import rocks.k7.rec.text.Segment
import rocks.k7.rec.text.SongText

private val chordStyle = SpanStyle(color = K7.accentSoft, fontWeight = FontWeight.Bold)

private val linkStyles = androidx.compose.ui.text.TextLinkStyles(chordStyle)

/** A chord that opens its diagram when tapped, when the screen has no column for them; else plain coloured text. */
private fun AnnotatedString.Builder.chord(text: String, symbol: String, onChord: ((String) -> Unit)?) {
    if (onChord == null) withStyle(chordStyle) { append(text) }
    else withLink(androidx.compose.ui.text.LinkAnnotation.Clickable("chord", linkStyles) { onChord(symbol) }) { append(text) }
}

private fun withChords(segments: List<Segment>, onChord: ((String) -> Unit)?): AnnotatedString = buildAnnotatedString {
    for (s in segments) {
        s.chord?.let { chord("[$it]", it, onChord) }
        append(s.text)
    }
}

/** A chord line cut into runs: each chord a tappable link, the gaps between them plain, so the columns stay put. */
private fun chordLine(text: String, onChord: ((String) -> Unit)?): AnnotatedString = buildAnnotatedString {
    for (run in SongText.chordRuns(text)) {
        if (run.chord) chord(run.text, run.text, onChord) else withStyle(chordStyle) { append(run.text) }
    }
}

/** The row of a line the song has reached: lit, and a tap on a timed one seeks there. */
private fun Modifier.followed(index: Int, active: Int?, timed: Set<Int>, onTap: (Int) -> Unit): Modifier =
    this.background(if (index == active) K7.accent.copy(alpha = 0.18f) else androidx.compose.ui.graphics.Color.Transparent)
        .let { if (index in timed) it.clickable { onTap(index) } else it }

/** Brings the line being sung to the top; the room [followPadding] adds lets the last lines get there too. */
@Composable
private fun FollowEffect(state: androidx.compose.foundation.lazy.LazyListState, active: Int?) {
    androidx.compose.runtime.LaunchedEffect(active) { active?.let { state.animateScrollToItem(it) } }
}

private fun followPadding(active: Int?, height: androidx.compose.ui.unit.Dp) =
    PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = if (active == null) 16.dp else maxOf(16.dp, height - 48.dp))

@Composable
fun ChordsView(text: String, semitones: Int, active: Int?, onTap: (Int) -> Unit, onChord: ((String) -> Unit)? = null) {
    val lines = remember(text, semitones) { SongText.displayLines(text, semitones) }
    val timed = remember(text) { LyricsTiming.byLine(text).map { it.line }.toSet() }
    val sideways = rememberScrollState()
    val state = androidx.compose.foundation.lazy.rememberLazyListState()
    FollowEffect(state, active?.let { rocks.k7.rec.text.ChordSheet.topLine(it, lines) })
    BoxWithConstraints { LazyColumn(state = state, contentPadding = followPadding(active, maxHeight)) {
        itemsIndexed(lines) { i, line ->
            val mono = Modifier.horizontalScroll(sideways)
            val base = androidx.compose.ui.text.TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp, lineHeight = 21.sp)
            when (line) {
                ParsedLine.Empty -> Text(" ", style = base, modifier = Modifier.followed(i, active, timed, onTap))
                is ParsedLine.Section -> Text(line.label, color = K7.textTertiary, fontWeight = FontWeight.Bold, style = base, modifier = Modifier.followed(i, active, timed, onTap))
                is ParsedLine.Chords -> Text(chordLine(line.text, onChord), color = K7.accentSoft, fontWeight = FontWeight.Bold, style = base, softWrap = false, modifier = mono.followed(i, active, timed, onTap))
                is ParsedLine.Lyrics -> Text(withChords(line.segments, onChord), color = K7.text, style = base, softWrap = false, modifier = mono.followed(i, active, timed, onTap))
            }
        }
    } }
}

@Composable
fun LyricsView(text: String, active: Int?, onTap: (Int) -> Unit) {
    val lines = remember(text) { SongText.displayLines(text, 0) }
    val timed = remember(text) { LyricsTiming.byLine(text).map { it.line }.toSet() }
    val state = androidx.compose.foundation.lazy.rememberLazyListState()
    FollowEffect(state, active)
    BoxWithConstraints { LazyColumn(state = state, contentPadding = followPadding(active, maxHeight)) {
        itemsIndexed(lines) { i, line ->
            val row = Modifier.followed(i, active, timed, onTap)
            when (line) {
                ParsedLine.Empty -> Text(" ", modifier = row)
                is ParsedLine.Section -> Text(line.label, color = K7.textTertiary, fontWeight = FontWeight.Bold, modifier = row)
                is ParsedLine.Chords -> Unit
                is ParsedLine.Lyrics -> Text(
                    line.segments.joinToString("") { it.text }, color = K7.text, fontSize = 19.sp,
                    fontWeight = FontWeight.SemiBold, lineHeight = 30.sp, modifier = row,
                )
            }
        }
    } }
}
