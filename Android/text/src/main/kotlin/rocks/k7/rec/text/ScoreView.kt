// ScoreView.kt: the score view's arithmetic (zoom ladder, opening scale, shift label), as on iOS (docs/score.md).
package rocks.k7.rec.text

object ScoreView {
    val zoomSteps = listOf(0.5, 0.75, 1.0, 1.25, 1.5, 2.0)
    const val TRANSPOSE_MIN = -12
    const val TRANSPOSE_MAX = 12

    /** The next zoom step in a direction, staying on the ladder even from a value off it. */
    fun zoomStep(current: Double, dir: Int): Double =
        if (dir > 0) zoomSteps.firstOrNull { it > current + 1e-9 } ?: zoomSteps.last()
        else zoomSteps.lastOrNull { it < current - 1e-9 } ?: zoomSteps.first()

    /** The old opening (half, three quarters, whole) raised two steps of the ladder: whole, 125 %, 150 %. */
    fun openingScale(widthDp: Float): Double = if (widthDp < 640) 1.0 else if (widthDp < 1025) 1.25 else 1.5

    /** A shift as a musician reads it: 0, ♯2, ♭3. */
    fun formatTranspose(n: Int): String = if (n == 0) "0" else (if (n > 0) "♯" else "♭") + kotlin.math.abs(n)
}
