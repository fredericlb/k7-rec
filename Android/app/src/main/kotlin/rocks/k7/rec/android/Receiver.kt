// Receiver.kt: the receiving side while the Receive screen is open: HTTPS server, Bonjour advertisement, pairing code.
// What a reader gets wrong: nothing listens unless this is started, and `stop` closes the socket and the advertisement.
package rocks.k7.rec.android

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import rocks.k7.rec.sync.HttpServer
import rocks.k7.rec.sync.Pairing
import rocks.k7.rec.sync.SyncService
import rocks.k7.rec.sync.TokenStore
import rocks.k7.rec.sync.hex
import java.net.Inet4Address
import java.net.NetworkInterface

private class PrefsTokens(context: Context) : TokenStore {
    private val prefs = context.getSharedPreferences("paired", Context.MODE_PRIVATE)
    override fun hashes(): Set<String> = prefs.getStringSet("hashes", emptySet()) ?: emptySet()
    override fun add(hash: String) { prefs.edit().putStringSet("hashes", hashes() + hash).apply() }
    override fun clear() { prefs.edit().remove("hashes").apply() }
}

class Receiver(private val context: Context, private val model: LibraryModel) {
    var listening by mutableStateOf(false)
        private set
    var code by mutableStateOf<String?>(null)
        private set
    var port by mutableIntStateOf(0)
        private set
    var addresses by mutableStateOf<List<String>>(emptyList())
        private set
    var received by mutableIntStateOf(0)
        private set
    /** The file arriving now, as its name, and how much of it is here (0 to 1). */
    var arriving by mutableStateOf<String?>(null)
        private set
    var arrivingFraction by mutableFloatStateOf(0f)
        private set
    var filesHere by mutableIntStateOf(0)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    /// True when a VPN is the default network: the iPhone may see this phone and still never connect.
    var vpn by mutableStateOf(false)
        private set

    private val tokens = PrefsTokens(context)
    private var server: HttpServer? = null
    private var pairing: Pairing? = null
    private var registration: NsdManager.RegistrationListener? = null
    private val main = Handler(Looper.getMainLooper())

    val pairedDevices: Int get() = tokens.hashes().size

    fun start() {
        if (listening) return
        try {
            val fp = DeviceCert.fingerprint()
            val pairing = Pairing(fp, tokens).also { this.pairing = it }
            val service = SyncService(model.mirror, model.files, pairing, onChange = {
                main.post { model.reload(); received++; code = pairing.code }
            }, onProgress = { path, held, total ->
                main.post {
                    if (held >= total) { arriving = null; filesHere++ } else { arriving = path.substringAfterLast('/'); arrivingFraction = held.toFloat() / total }
                }
            })
            // The port is kept between sessions, so an iPhone's saved address stays good; a taken port is replaced.
            val ports = context.getSharedPreferences("receiver", Context.MODE_PRIVATE)
            val factory = DeviceCert.sslContext().serverSocketFactory
            val socket = try { factory.createServerSocket(ports.getInt("port", 0)) } catch (e: java.io.IOException) { factory.createServerSocket(0) }
            ports.edit().putInt("port", socket.localPort).apply()
            server = HttpServer(socket, service::handle).also { it.start() }
            port = socket.localPort
            addresses = localAddresses()
            vpn = Vpn.active(context)
            code = pairing.newCode()
            advertise(port, hex(fp).take(16))
            ReceiveService.start(context)
            listening = true
            error = null
        } catch (e: Exception) {
            error = e.message ?: e.toString()
            stop()
        }
    }

    /** A new code after one was used or locked. */
    fun newCode() { code = pairing?.newCode() }

    fun forgetDevices() { tokens.clear() }

    fun stop() {
        ReceiveService.stop(context)
        registration?.let { runCatching { (context.getSystemService(Context.NSD_SERVICE) as NsdManager).unregisterService(it) } }
        registration = null
        server?.stop()
        server = null
        pairing?.close()
        pairing = null
        code = null
        listening = false
    }

    private fun advertise(port: Int, fp: String) {
        val info = NsdServiceInfo().apply {
            serviceName = android.os.Build.MODEL ?: "Android"
            serviceType = "_k7rec._tcp."
            setPort(port)
            setAttribute("fp", fp)
        }
        val listener = object : NsdManager.RegistrationListener {
            override fun onServiceRegistered(i: NsdServiceInfo) = Unit
            override fun onRegistrationFailed(i: NsdServiceInfo, code: Int) { main.post { error = "Bonjour: $code" } }
            override fun onServiceUnregistered(i: NsdServiceInfo) = Unit
            override fun onUnregistrationFailed(i: NsdServiceInfo, code: Int) = Unit
        }
        registration = listener
        (context.getSystemService(Context.NSD_SERVICE) as NsdManager).registerService(info, NsdManager.PROTOCOL_DNS_SD, listener)
    }

    private fun localAddresses(): List<String> =
        NetworkInterface.getNetworkInterfaces().toList().filter { it.isUp && !it.isLoopback }
            .flatMap { it.inetAddresses.toList() }.filterIsInstance<Inet4Address>().map { it.hostAddress ?: "" }.filter { it.isNotEmpty() }
}
