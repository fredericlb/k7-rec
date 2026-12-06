// Theme.kt: the Material 3 theme built from the K7 tokens; dark only, as on iOS.
package rocks.k7.rec.android.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable

private val scheme = darkColorScheme(
    primary = K7.accent, onPrimary = K7.onAccent, background = K7.ground, onBackground = K7.text,
    surface = K7.surfaceSolid, onSurface = K7.text, onSurfaceVariant = K7.textSecondary,
    outline = K7.separator, error = K7.danger,
)

@Composable
fun K7Theme(content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = scheme, content = content)
}
