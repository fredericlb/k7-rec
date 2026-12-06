// LineAlign.kt: order-keeping alignment of two lists of normalised lines by similarity.
// A score is compared for EQUALITY on the way back, so the arithmetic order here is the TS's on purpose.
package rocks.k7.rec.text

import kotlin.math.max
import kotlin.math.min

/** A pairing allowing different LINE BREAKS: a run of `ni` sheet lines against `nj` fetched ones. */
data class Span(val i: Int, val ni: Int, val j: Int, val nj: Int)

object LineAlign {
    // Levenshtein over UTF-16 units, like fastest-levenshtein on a JS string.
    internal fun distance(a: String, b: String): Int {
        if (a.isEmpty()) return b.length
        if (b.isEmpty()) return a.length
        var prev = IntArray(b.length + 1) { it }
        var cur = IntArray(b.length + 1)
        for (i in 1..a.length) {
            cur[0] = i
            for (j in 1..b.length) {
                val sub = prev[j - 1] + if (a[i - 1] == b[j - 1]) 0 else 1
                cur[j] = min(min(prev[j] + 1, cur[j - 1] + 1), sub)
            }
            val t = prev; prev = cur; cur = t
        }
        return prev[b.length]
    }

    /** How alike two normalised lines are, from 0 to 1. */
    fun similarity(a: String, b: String): Double {
        val longest = max(a.length, b.length)
        return if (longest == 0) 1.0 else 1 - distance(a, b).toDouble() / longest
    }

    /** Pairs (i, j) matching `a[i]` with `b[j]`, in order on both sides, scoring the most similarity. */
    fun alignLines(a: List<String>, b: List<String>, threshold: Double): List<Pair<Int, Int>> {
        val rows = a.size
        val cols = b.size
        val score = Array(rows + 1) { DoubleArray(cols + 1) }
        val sim = Array(rows) { DoubleArray(cols) }
        for (i in 1..rows) for (j in 1..cols) {
            val s = similarity(a[i - 1], b[j - 1])
            sim[i - 1][j - 1] = s
            val pair = if (s >= threshold) score[i - 1][j - 1] + s else -1.0
            score[i][j] = max(max(score[i - 1][j], score[i][j - 1]), pair)
        }
        val pairs = mutableListOf<Pair<Int, Int>>()
        var i = rows
        var j = cols
        while (i > 0 && j > 0) {
            val s = sim[i - 1][j - 1]
            if (s >= threshold && score[i][j] == score[i - 1][j - 1] + s) {
                pairs += (i - 1) to (j - 1)
                i--
                j--
            } else if (score[i][j] == score[i - 1][j]) {
                i--
            } else {
                j--
            }
        }
        return pairs.reversed()
    }

    private sealed interface Step {
        data object Up : Step
        data object Left : Step
        data class Joined(val span: Span) : Step
    }

    /** Spans in order on both sides; a two-line span must beat either line alone, see docs/text.md. */
    fun alignSpans(a: List<String>, b: List<String>, threshold: Double, joinable: List<Boolean> = emptyList()): List<Span> {
        fun joined(xs: List<String>, ok: (Int) -> Boolean): List<String> =
            xs.indices.map { k -> if (k + 1 < xs.size && ok(k)) "${xs[k]} ${xs[k + 1]}" else "" }
        val a2 = joined(a) { k -> if (k < joinable.size) joinable[k] else true }
        val b2 = joined(b) { true }
        val rows = a.size
        val cols = b.size
        val score = Array(rows + 1) { DoubleArray(cols + 1) }
        val step = Array(rows + 1) { arrayOfNulls<Step>(cols + 1) }
        val shapes = listOf(1 to 1, 1 to 2, 2 to 1)
        for (i in 0..rows) for (j in 0..cols) {
            if (i == 0 && j == 0) continue
            var best = Double.NEGATIVE_INFINITY
            var pick: Step? = null
            if (i > 0 && score[i - 1][j] > best) { best = score[i - 1][j]; pick = Step.Up }
            if (j > 0 && score[i][j - 1] > best) { best = score[i][j - 1]; pick = Step.Left }
            for ((ni, nj) in shapes) {
                if (i < ni || j < nj) continue
                val left = if (ni == 1) a[i - ni] else a2[i - ni]
                val right = if (nj == 1) b[j - nj] else b2[j - nj]
                if (left.isEmpty() || right.isEmpty()) continue
                val s = similarity(left, right)
                if (s < threshold) continue
                if (ni + nj > 2) {
                    val alone = if (ni == 2) max(similarity(a[i - 2], b[j - 1]), similarity(a[i - 1], b[j - 1]))
                    else max(similarity(a[i - 1], b[j - 2]), similarity(a[i - 1], b[j - 1]))
                    if (s <= alone) continue
                }
                // Weighted by the lines it covers, so a split explaining both halves beats half of it.
                val v = score[i - ni][j - nj] + (s * (ni + nj).toDouble()) / 2
                if (v > best) { best = v; pick = Step.Joined(Span(i - ni, ni, j - nj, nj)) }
            }
            score[i][j] = best
            step[i][j] = pick
        }
        val spans = mutableListOf<Span>()
        var i = rows
        var j = cols
        while (i > 0 || j > 0) {
            when (val s = step[i][j] ?: break) {
                Step.Up -> i--
                Step.Left -> j--
                is Step.Joined -> { spans += s.span; i = s.span.i; j = s.span.j }
            }
        }
        return spans.reversed()
    }
}
