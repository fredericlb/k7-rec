// TextViews.kt: the chords view (monospace, scrolled sideways, never wrapped) and the lyrics view (the words).
package rocks.k7.rec.android.ui

import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.text.ParsedLine
import rocks.k7.rec.text.Segment
import rocks.k7.rec.text.SongText

private val chordStyle = SpanStyle(color = K7.accentSoft, fontWeight = FontWeight.Bold)

private fun withChords(segments: List<Segment>): AnnotatedString = buildAnnotatedString {
    for (s in segments) {
        s.chord?.let { withStyle(chordStyle) { append("[$it]") } }
        append(s.text)
    }
}

@Composable
fun ChordsView(text: String, semitones: Int) {
    val lines = remember(text, semitones) { SongText.displayLines(text, semitones) }
    val sideways = rememberScrollState()
    LazyColumn(contentPadding = PaddingValues(16.dp)) {
        itemsIndexed(lines) { _, line ->
            val mono = Modifier.horizontalScroll(sideways)
            val base = androidx.compose.ui.text.TextStyle(fontFamily = FontFamily.Monospace, fontSize = 13.sp, lineHeight = 21.sp)
            when (line) {
                ParsedLine.Empty -> Text(" ", style = base)
                is ParsedLine.Section -> Text(line.label, color = K7.textTertiary, fontWeight = FontWeight.Bold, style = base)
                is ParsedLine.Chords -> Text(line.text, color = K7.accentSoft, fontWeight = FontWeight.Bold, style = base, softWrap = false, modifier = mono)
                is ParsedLine.Lyrics -> Text(withChords(line.segments), color = K7.text, style = base, softWrap = false, modifier = mono)
            }
        }
    }
}

@Composable
fun LyricsView(text: String) {
    val lines = remember(text) { SongText.displayLines(text, 0) }
    LazyColumn(contentPadding = PaddingValues(16.dp)) {
        itemsIndexed(lines) { _, line ->
            when (line) {
                ParsedLine.Empty -> Text(" ")
                is ParsedLine.Section -> Text(line.label, color = K7.textTertiary, fontWeight = FontWeight.Bold)
                is ParsedLine.Chords -> Unit
                is ParsedLine.Lyrics -> Text(
                    line.segments.joinToString("") { it.text }, color = K7.text, fontSize = 19.sp,
                    fontWeight = FontWeight.SemiBold, lineHeight = 30.sp,
                )
            }
        }
    }
}
