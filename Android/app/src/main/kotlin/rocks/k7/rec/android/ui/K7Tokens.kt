// K7Tokens.kt: the K7 design system's Rec theme (values of App/Sources/Screens/K7Tokens.swift); dark only.
// Replace the values when the tokens change; screens read colours from here, never a literal.
package rocks.k7.rec.android.ui

import androidx.compose.ui.graphics.Color

object K7 {
    val ground = Color(0xFF0F0703)
    val surfaceSolid = Color(0xFF1C140F)
    val surfaceCard = Color(0x0FFFFFFF)
    val hairlineCard = Color(0x12FFFFFF)
    val separator = Color(0x1AFFFFFF)
    val text = Color(0xFFFBF5EF)
    val textSecondary = Color(0xFFC9BBAE)
    val textTertiary = Color(0xFFB8A898)
    val accent = Color(0xFFFF7A1A)
    val onAccent = Color(0xFF1F0D00)
    val accentSoft = Color(0xFFFFD9B0)
    val highlight = Color(0xFF7FD4FF)
    val danger = Color(0xFFD0343A)
    /// Recording, and nothing else (the tokens' `record`).
    val record = Color(0xFFFF5A52)
    /// A warning's text (the tokens' `warningText`).
    val warning = Color(0xFFFFD89A)
}
