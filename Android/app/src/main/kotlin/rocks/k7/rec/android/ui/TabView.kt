// TabView.kt: tab is drawn, not printed: a staff on the ASCII's column grid, one monospace advance per character.
// Frets cut their string, bars cross the strings, a string's comment stands at the staff's right (docs/text.md).
package rocks.k7.rec.android.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.foundation.clickable
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.text.SongText
import rocks.k7.rec.text.TabBlock
import rocks.k7.rec.text.TabEvent
import rocks.k7.rec.text.TabNode
import rocks.k7.rec.text.TabSystem
import rocks.k7.rec.text.Tablature

private const val SIZE = 13f

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun TabView(text: String) {
    val (header, body) = remember(text) { SongText.tabParts(Tablature.parse(text)) }
    val blocks = remember(body) { SongText.tabBlocks(body) }
    var showHeader by remember(text) { mutableStateOf(false) }
    Column(Modifier.verticalScroll(rememberScrollState()).padding(16.dp)) {
        if (header.isNotEmpty()) {
            Text(
                if (showHeader) "Hide header" else "Show header", color = K7.accentSoft,
                modifier = Modifier.clickable { showHeader = !showHeader }.padding(vertical = 8.dp),
            )
            if (showHeader) for (n in header) Node(n)
        }
        for (block in blocks) when (block) {
            is TabBlock.Node -> Node(block.node)
            is TabBlock.Systems -> FlowRow(horizontalArrangement = Arrangement.spacedBy(26.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                for (s in block.systems) Staff(s)
            }
        }
    }
}

@Composable
private fun Node(node: TabNode) {
    when (node) {
        TabNode.Empty -> Text(" ", fontSize = (SIZE * 0.7f).sp)
        is TabNode.Section -> Text(node.label.uppercase(), color = K7.accentSoft, fontWeight = FontWeight.Bold, fontSize = 12.sp, modifier = Modifier.padding(top = 10.dp))
        is TabNode.Text -> Text(node.text, color = K7.textSecondary, fontFamily = FontFamily.Monospace, fontSize = SIZE.sp)
        is TabNode.System -> Staff(node.system)
    }
}

@Composable
private fun Staff(system: TabSystem) {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val mono = TextStyle(fontFamily = FontFamily.Monospace, fontSize = SIZE.sp)
    // One column is one monospace advance, so a character's index in the ASCII is its x.
    val col = remember(measurer) { measurer.measure("0", mono).size.width.toFloat() }
    val row = with(density) { (18f * SIZE / 13f).dp.toPx() }
    val pad = row * 0.7f
    val gutter = col * maxOf(system.strings.maxOfOrNull { it.label.length } ?: 0, 1) + col * 1.5f
    val italic = mono.copy(fontStyle = FontStyle.Italic)
    val notes = system.comments.maxOfOrNull { if (it.isEmpty()) 0f else measurer.measure(it, italic).size.width.toFloat() } ?: 0f
    val staffEnd = gutter + system.cols * col + col
    val width = staffEnd + if (notes > 0) col * 2 + notes else 0f
    val height = pad * 2 + maxOf(system.strings.size - 1, 0) * row
    val spoken = remember(system) { SongText.tabSpoken(system) }

    Column(Modifier.horizontalScroll(rememberScrollState()).semantics { contentDescription = "Tablature: $spoken" }) {
        Canvas(Modifier.width(with(density) { width.toDp() }).height(with(density) { height.toDp() })) {
            val y = { r: Int -> pad + r * row }
            val start = gutter + col / 2
            val end = gutter + (system.cols - 0.5f) * col
            val line = K7.text.copy(alpha = 0.3f)
            fun stroke(x1: Float, x2: Float, yy: Float) { if (x2 >= x1) drawLine(line, Offset(x1, yy), Offset(x2, yy), 1f) }
            for ((r, string) in system.strings.withIndex()) {
                var from = start
                for (e in string.events) {
                    val x = gutter + e.col * col
                    stroke(from, x - 1, y(r))
                    from = x + e.text.length * col + 1
                }
                stroke(from, end, y(r))
                label(measurer, string.label, mono.copy(fontWeight = FontWeight.Bold, color = K7.accentSoft), gutter - col * 0.6f, y(r), right = true)
                for (e in string.events) {
                    val style = if (e.kind == TabEvent.Kind.FRET) mono.copy(fontWeight = FontWeight.Bold, color = K7.text) else mono.copy(color = K7.textSecondary)
                    label(measurer, e.text, style, gutter + e.col * col, y(r), right = false)
                }
            }
            for ((r, comment) in system.comments.withIndex()) if (comment.isNotEmpty()) {
                label(measurer, comment, italic.copy(color = K7.textSecondary), staffEnd + col * 2, y(r), right = false)
            }
            for (b in system.bars) {
                val x = gutter + b * col + col / 2
                drawLine(K7.text.copy(alpha = 0.45f), Offset(x, y(0)), Offset(x, y(system.strings.size - 1)), 1f)
            }
        }
    }
}

// Text centred on a string's line, ending at x (a label) or starting at it (a fret).
private fun androidx.compose.ui.graphics.drawscope.DrawScope.label(
    measurer: TextMeasurer, text: String, style: TextStyle, x: Float, y: Float, right: Boolean,
) {
    val r = measurer.measure(text, style)
    drawText(r, topLeft = Offset(if (right) x - r.size.width else x, y - r.size.height / 2f))
}
