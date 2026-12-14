// DiagramViews.kt: a chord drawn for the reader's instrument: a guitar fingering or a piano's keys, on a Canvas.
// An unknown chord shows its name alone, as on the iPhone.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.text.ChordDiagrams
import rocks.k7.rec.text.ChordFingering
import rocks.k7.rec.text.PianoChord
import rocks.k7.rec.text.PianoVoicing

/** Guitar or piano, over the diagrams; the reader's choice, kept for every song. */
@Composable
fun InstrumentSwitch(piano: Boolean, onChange: (Boolean) -> Unit) {
    Row(Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(K7.surfaceCard).padding(3.dp)) {
        for ((label, isPiano) in listOf("Guitar" to false, "Piano" to true)) {
            val on = piano == isPiano
            Box(
                Modifier.weight(1f).clip(RoundedCornerShape(15.dp)).background(if (on) K7.accent else Color.Transparent)
                    .clickable { onChange(isPiano) }.defaultMinSize(minHeight = 48.dp),
                contentAlignment = Alignment.Center,
            ) { Text(label, color = if (on) K7.onAccent else K7.text) }
        }
    }
}

/** A chord's name over its diagram, for the instrument the reader chose. */
@Composable
fun DiagramCard(symbol: String, piano: Boolean, diagrams: ChordDiagrams, cell: Int = 84) {
    Column(Modifier.padding(horizontal = 12.dp, vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(symbol, color = K7.text, fontWeight = FontWeight.Bold, fontSize = 17.sp)
        val voicing = if (piano) PianoChord.voicing(symbol) else null
        val fingering = if (!piano) diagrams.fingering(symbol) else null
        when {
            voicing != null -> PianoChordView(voicing, Modifier.width((cell * 1.65).dp).height((cell * 0.8).dp).clearAndSetSemantics { })
            fingering != null -> ChordDiagramView(fingering, Modifier.width(cell.dp).height((cell * 7 / 6).dp).clearAndSetSemantics { })
            else -> Text("no diagram", color = K7.textSecondary, fontSize = 12.sp, modifier = Modifier.padding(vertical = 24.dp))
        }
    }
}

/** Every chord the song uses, transposed, drawn once, in a column at the right of the chords. */
@Composable
fun DiagramColumn(chords: List<String>, piano: Boolean, diagrams: ChordDiagrams, onInstrument: (Boolean) -> Unit, modifier: Modifier = Modifier) {
    Column(modifier.verticalScroll(rememberScrollState()).semantics { contentDescription = "Chord diagrams" }, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        InstrumentSwitch(piano, onInstrument)
        for (c in chords) Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(K7.surfaceCard), contentAlignment = Alignment.Center) {
            DiagramCard(c, piano, diagrams)
        }
    }
}

/** One fingering: strings, frets, dots, barres, open and muted marks, the base fret when above the nut. */
@Composable
fun ChordDiagramView(f: ChordFingering, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    Canvas(modifier) {
        val strings = maxOf(f.frets.size, 2)
        val frets = 5
        val d = density
        val left = 14 * d; val top = 22 * d
        val w = size.width - left - 14 * d; val h = size.height - top - 8 * d
        val dx = w / (strings - 1); val dy = h / frets; val r = 6.5f * d
        fun x(s: Int) = left + s * dx
        fun y(fr: Int) = top + fr * dy
        val line = K7.text
        for (s in 0 until strings) drawLine(line.copy(alpha = 0.35f), Offset(x(s), y(0)), Offset(x(s), y(frets)), d)
        for (fr in 0..frets) {
            val nut = fr == 0 && f.baseFret == 1
            drawLine(line.copy(alpha = if (nut) 0.9f else 0.35f), Offset(x(0), y(fr)), Offset(x(strings - 1), y(fr)), if (nut) 3 * d else d)
        }
        if (f.baseFret > 1) text(measurer, "${f.baseFret}fr", Offset(2 * d, y(0) + dy / 2), 10, K7.textSecondary, centerY = true)
        for (barre in f.barres) {
            val held = f.frets.indices.filter { f.frets[it] == barre }
            if (held.isNotEmpty()) {
                val mid = y(barre - 1) + dy / 2
                drawRoundRect(K7.accentSoft, Offset(x(held.first()) - r, mid - r), Size(x(held.last()) - x(held.first()) + 2 * r, 2 * r), CornerRadius(r))
            }
        }
        for ((s, fret) in f.frets.withIndex()) when {
            fret > 0 -> drawCircle(K7.accentSoft, r, Offset(x(s), y(fret - 1) + dy / 2))
            fret == 0 -> drawCircle(K7.textSecondary, 4 * d, Offset(x(s), 11 * d), style = Stroke(1.6f * d))
            else -> {
                val c = Offset(x(s), 11 * d); val a = 3.5f * d
                drawLine(K7.textSecondary, c + Offset(-a, -a), c + Offset(a, a), 1.6f * d)
                drawLine(K7.textSecondary, c + Offset(a, -a), c + Offset(-a, a), 1.6f * d)
            }
        }
    }
}

private val blacks = setOf(1, 3, 6, 8, 10)
private fun isBlack(k: Int) = (((k % 12) + 12) % 12) in blacks

/** A piano chord: the keys from a white key below the lowest (named) to one above the highest, the fingers under them, the bass marked L. */
@Composable
fun PianoChordView(v: PianoVoicing, modifier: Modifier = Modifier) {
    val measurer = rememberTextMeasurer()
    Canvas(modifier) {
        val all = v.keys + listOfNotNull(v.bass)
        var lo = all.min() - 1
        var hi = all.max() + 1
        while (isBlack(lo)) lo--
        while (isBlack(hi)) hi++
        val whites = (lo..hi).filter { !isBlack(it) }
        val label = 16 * density
        val h = size.height - label; val ww = size.width / whites.size
        val bw = ww * 0.62f; val bh = h * 0.6f
        fun x(k: Int) = if (isBlack(k)) whites.indexOf(k + 1) * ww - bw / 2 else whites.indexOf(k) * ww
        fun lit(k: Int): Color? = if (k in v.keys) K7.accentSoft else if (k == v.bass) K7.accentSoft.copy(alpha = 0.5f) else null
        for (k in whites) drawRoundRect(lit(k) ?: Color.White.copy(alpha = 0.92f), Offset(x(k) + 0.5f, 0f), Size(ww - 1, h), CornerRadius(3 * density))
        for (k in lo..hi) if (isBlack(k)) drawRoundRect(lit(k) ?: Color.Black, Offset(x(k), 0f), Size(bw, bh), CornerRadius(2 * density))
        // The first key is named, so the reader finds the stretch on their own keyboard.
        text(measurer, PianoChord.whiteName(lo).orEmpty(), Offset(ww / 2, h - 8 * density), 10, Color.Black, centerX = true, centerY = true, bold = true)
        fun mark(t: String, k: Int) = text(measurer, t, Offset(x(k) + (if (isBlack(k)) bw else ww) / 2, h + label / 2), 11, K7.textSecondary, centerX = true, centerY = true, bold = true)
        for ((k, fi) in v.keys.zip(v.fingers)) mark("$fi", k)
        v.bass?.let { mark("L", it) }
    }
}

private fun DrawScope.text(
    m: TextMeasurer, t: String, at: Offset, sp: Int, color: Color, centerX: Boolean = false, centerY: Boolean = false, bold: Boolean = false,
) {
    val r = m.measure(t, TextStyle(fontSize = sp.sp, color = color, fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal))
    drawText(r, topLeft = Offset(if (centerX) at.x - r.size.width / 2 else at.x, if (centerY) at.y - r.size.height / 2 else at.y))
}
