// RemoteModel.kt: the phone's side of driving a K7: the K7s found and paired, the live state, and the four orders.
// What a reader gets wrong: the take is the K7's whatever happens here; a lost link only stops the display, and the
// event loop reconnects until the screen is left.
package rocks.k7.rec.android

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import rocks.k7.rec.remote.PairedK7
import rocks.k7.rec.remote.PinnedTransport
import rocks.k7.rec.remote.RemoteClient
import rocks.k7.rec.remote.RemoteException
import rocks.k7.rec.remote.RemoteSong
import rocks.k7.rec.remote.RemoteState
import rocks.k7.rec.remote.TakeFetcher
import rocks.k7.rec.store.Json
import rocks.k7.rec.sync.hex
import rocks.k7.rec.sync.unhex

data class FoundK7(val name: String, val host: String, val port: Int)

class RemoteModel(private val context: Context, private val library: LibraryModel) {
    private val prefs = context.getSharedPreferences("remote", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
    private val nsd = context.getSystemService(Context.NSD_SERVICE) as NsdManager

    var paired by mutableStateOf(load())
        private set
    var found by mutableStateOf<List<FoundK7>>(emptyList())
        private set
    var current by mutableStateOf<PairedK7?>(null)
        private set
    var connected by mutableStateOf(false)
        private set
    var state by mutableStateOf(RemoteState())
        private set
    var songs by mutableStateOf<List<RemoteSong>>(emptyList())
        private set
    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    /// The take the last stop saved, shown until the next order.
    var lastTake by mutableStateOf<String?>(null)
        private set
    /// What the phone is bringing over from the K7 now ("Rehearsal, 42%"), nil when nothing is.
    var fetching by mutableStateOf<String?>(null)
        private set
    /// The titles of the takes brought over since this screen opened.
    var brought by mutableStateOf<List<String>>(emptyList())
        private set

    private var loop: Job? = null
    /// The open event stream, closed to end a blocked read at once when the screen is left.
    @Volatile private var streaming: java.io.InputStream? = null
    private var discovery: NsdManager.DiscoveryListener? = null

    // MARK: the paired K7s

    private fun load(): List<PairedK7> {
        val list = runCatching { Json.parse(prefs.getString("paired", "[]") ?: "[]") as? List<*> }.getOrNull() ?: return emptyList()
        return list.mapNotNull { m ->
            val r = m as? Map<*, *> ?: return@mapNotNull null
            PairedK7(r["name"] as? String ?: return@mapNotNull null, r["host"] as? String ?: return@mapNotNull null, (r["port"] as? Number)?.toInt() ?: return@mapNotNull null,
                r["fp"] as? String ?: return@mapNotNull null, r["token"] as? String ?: return@mapNotNull null, r["service"] as? String)
        }
    }

    private fun save(list: List<PairedK7>) {
        paired = list
        prefs.edit().putString("paired", Json.write(list.map { mapOf("name" to it.name, "host" to it.host, "port" to it.port, "fp" to it.fingerprintHex, "token" to it.token, "service" to it.service) })).apply()
    }

    fun forget(k7: PairedK7) {
        if (current == k7) disconnect()
        save(paired - k7)
    }

    // MARK: pairing

    fun pair(host: String, port: Int, code: String, service: String? = null) {
        if (busy) return
        busy = true
        error = null
        scope.launch {
            try {
                val transport = PinnedTransport(host, port, null)
                val (token, fp) = RemoteClient.pair(transport, code.filter { it.isDigit() }, android.os.Build.MODEL ?: "Android")
                val k7 = PairedK7(service ?: host, host, port, hex(fp), token, service)
                withContext(Dispatchers.Main) { save(paired.filter { it.host != host || it.port != port } + k7); connect(k7) }
            } catch (e: Exception) {
                fail(e)
            } finally {
                withContext(Dispatchers.Main) { busy = false }
            }
        }
    }

    // MARK: the live link

    fun connect(k7: PairedK7) {
        disconnect()
        current = k7
        error = null
        loop = scope.launch {
            var where = k7
            while (isActive) {
                // A K7 found by name may have another address now.
                found.firstOrNull { it.name == k7.service }?.let { where = k7.copy(host = it.host, port = it.port) }
                val client = RemoteClient(PinnedTransport(where.host, where.port, unhex(where.fingerprintHex)), where.token)
                try {
                    val first = client.state()
                    val list = client.songs()
                    withContext(Dispatchers.Main) { state = first; songs = list; connected = true; error = null }
                    client.openEvents().use { input -> streaming = input; for (s in client.events(input)) { if (!isActive) break; withContext(Dispatchers.Main) { state = s } } }
                } catch (e: RemoteException) {
                    if (e.status == 401) { withContext(Dispatchers.Main) { error = "This K7 forgot this phone. Pair again."; connected = false }; return@launch }
                    fail(e)
                } catch (e: Exception) {
                    fail(e)
                }
                withContext(Dispatchers.Main) { connected = false }
                delay(2_000)
            }
        }
    }

    fun disconnect() {
        runCatching { streaming?.close() }
        streaming = null
        loop?.cancel()
        loop = null
        connected = false
        current = null
        state = RemoteState()
    }

    private suspend fun fail(e: Exception) {
        val text = when {
            e is RemoteException -> e.message ?: "The K7 refused."
            e is java.net.ConnectException || e is java.net.SocketTimeoutException || e is java.net.UnknownHostException ->
                "The K7 could not be reached. Is K7 REC open there, with Remote control on?" + if (Vpn.active(context)) " " + Vpn.HINT else ""
            e is javax.net.ssl.SSLException -> "This is not the K7 that was paired."
            else -> e.message ?: e.toString()
        }
        withContext(Dispatchers.Main) { error = text }
    }

    // MARK: the orders

    private fun order(work: (RemoteClient) -> RemoteState) {
        val k7 = current ?: return
        if (busy) return
        busy = true
        error = null
        scope.launch {
            try {
                val s = work(RemoteClient(PinnedTransport(k7.host, k7.port, unhex(k7.fingerprintHex), answerTimeoutMs = 60_000), k7.token))
                withContext(Dispatchers.Main) { state = s; lastTake = s.takeId ?: lastTake }
                // A take just stopped is brought over at once: it is what the person came to record.
                s.takeId?.let { fetch(listOf(it), RemoteClient(PinnedTransport(k7.host, k7.port, unhex(k7.fingerprintHex)), k7.token)) }
            } catch (e: Exception) {
                fail(e)
            } finally {
                withContext(Dispatchers.Main) { busy = false }
            }
        }
    }

    /// Brings the takes of this K7 that this phone does not hold yet, newest first, at most twenty.
    fun fetchMissing() {
        val k7 = current ?: return
        if (fetching != null) return
        fetching = "Looking at the K7's takes…"
        error = null
        scope.launch {
            try {
                val client = RemoteClient(PinnedTransport(k7.host, k7.port, unhex(k7.fingerprintHex)), k7.token)
                val have = library.mirror.takes().map { it.id }.toSet()
                val missing = client.takes().filter { it.id !in have }.take(20).map { it.id }
                if (missing.isEmpty()) withContext(Dispatchers.Main) { fetching = null; error = "This phone already holds every take of the K7." } else fetch(missing, client)
            } catch (e: Exception) {
                withContext(Dispatchers.Main) { fetching = null }
                fail(e)
            }
        }
    }

    private suspend fun fetch(ids: List<String>, client: RemoteClient) {
        val fetcher = TakeFetcher(client, library.files, library.mirror)
        try {
            for ((n, id) in ids.withIndex()) {
                withContext(Dispatchers.Main) { fetching = "Bringing take ${n + 1} of ${ids.size}…" }
                var last = -1
                val title = fetcher.fetch(id) { held, total ->
                    val pct = if (total > 0) (held * 100 / total).toInt() else 0
                    if (pct != last) { last = pct; scope.launch(Dispatchers.Main) { fetching = "Bringing take ${n + 1} of ${ids.size}, $pct%" } }
                }
                withContext(Dispatchers.Main) { library.reload(); brought = brought + title }
            }
        } catch (e: Exception) {
            fail(e)
        } finally {
            withContext(Dispatchers.Main) { fetching = null }
        }
    }

    fun record(songId: String?) { lastTake = null; order { it.record(songId) } }
    fun pause() = order { it.pause() }
    fun resume() = order { it.resume() }
    fun stop() = order { it.stop() }

    // MARK: finding K7s

    fun startDiscovery() {
        if (discovery != null) return
        val listener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(type: String) = Unit
            override fun onDiscoveryStopped(type: String) = Unit
            override fun onStartDiscoveryFailed(type: String, code: Int) = Unit
            override fun onStopDiscoveryFailed(type: String, code: Int) = Unit
            override fun onServiceFound(info: NsdServiceInfo) {
                @Suppress("DEPRECATION")
                nsd.resolveService(info, object : NsdManager.ResolveListener {
                    override fun onResolveFailed(i: NsdServiceInfo, code: Int) = Unit
                    override fun onServiceResolved(i: NsdServiceInfo) {
                        val host = i.host?.hostAddress ?: return
                        val k7 = FoundK7(i.serviceName, host, i.port)
                        scope.launch(Dispatchers.Main) { found = found.filter { it.name != k7.name } + k7 }
                    }
                })
            }

            override fun onServiceLost(info: NsdServiceInfo) {
                scope.launch(Dispatchers.Main) { found = found.filter { it.name != info.serviceName } }
            }
        }
        discovery = listener
        runCatching { nsd.discoverServices("_k7remote._tcp.", NsdManager.PROTOCOL_DNS_SD, listener) }
    }

    fun stopDiscovery() {
        discovery?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        discovery = null
        found = emptyList()
    }

    fun close() { disconnect(); stopDiscovery() }
}
