// ReceiveScreen.kt: listen for the iPhone while open: the pairing code, where to find this phone, what has come in.
package rocks.k7.rec.android.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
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
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import rocks.k7.rec.android.Receiver

@Composable
fun ReceiveScreen(receiver: Receiver, onBack: () -> Unit) {
    // The server runs while this screen is open; a foreground service keeps the process and the Wi-Fi radio awake with the display off.
    val notifications = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { }
    DisposableEffect(Unit) {
        notifications.launch(android.Manifest.permission.POST_NOTIFICATIONS)
        receiver.start()
        onDispose { receiver.stop() }
    }
    Column(Modifier.fillMaxSize().background(K7.ground).safeDrawingPadding().padding(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = K7.text) }
            Text("Receive from iPhone", color = K7.text, style = MaterialTheme.typography.titleLarge)
        }
        Text(
            "On your iPhone open K7 REC, Settings, Send to Android, pick this phone and type the code. Receiving goes on with the screen off; leaving this page stops it.",
            color = K7.textSecondary, modifier = Modifier.padding(vertical = 12.dp),
        )
        receiver.error?.let { Text(it, color = K7.danger) }
        if (receiver.vpn) Text(rocks.k7.rec.android.Vpn.HINT, color = K7.warning, modifier = Modifier.padding(bottom = 12.dp))
        val code = receiver.code
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(24.dp)).background(K7.surfaceCard).padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (code != null) {
                Text(code.chunked(3).joinToString(" "), color = K7.accent, fontSize = 44.sp, fontFamily = FontFamily.Monospace)
                Text("Pairing code", color = K7.textSecondary)
            } else if (receiver.listening) {
                Text("Paired", color = K7.text, style = MaterialTheme.typography.titleMedium)
                Text("New code", color = K7.accentSoft, modifier = Modifier.clickable { receiver.newCode() }.defaultMinSize(minHeight = 48.dp).padding(top = 8.dp))
            }
        }
        if (receiver.listening) {
            Text(
                "Address: ${receiver.addresses.joinToString(", ").ifEmpty { "no network" }}   Port: ${receiver.port}",
                color = K7.textTertiary, modifier = Modifier.padding(top = 16.dp),
            )
            Text("Changes received: ${receiver.received}   Files: ${receiver.filesHere}", color = K7.textTertiary)
            receiver.arriving?.let { name ->
                Text("Receiving $name", color = K7.accentSoft, modifier = Modifier.padding(top = 12.dp))
                androidx.compose.material3.LinearProgressIndicator(
                    progress = { receiver.arrivingFraction }, color = K7.accent, trackColor = K7.separator,
                    modifier = Modifier.fillMaxWidth().padding(top = 6.dp),
                )
            }
            Text("Paired iPhones: ${receiver.pairedDevices}", color = K7.textTertiary)
            Text("Forget paired iPhones", color = K7.accentSoft, modifier = Modifier.clickable { receiver.forgetDevices() }.defaultMinSize(minHeight = 48.dp).padding(top = 12.dp))
        }
    }
}
