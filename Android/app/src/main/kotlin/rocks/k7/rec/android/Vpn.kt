// Vpn.kt: whether the phone's default network is a VPN, which can send replies to the LAN into its tunnel.
// What a reader gets wrong: with a tunnel that takes every route, a K7 or an iPhone sees this device (Bonjour works,
// a ping answers) yet no TCP connection completes; the app can only say so (docs/push.md).
package rocks.k7.rec.android

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities

object Vpn {
    /** A hint only: it must never be the reason a receiver or a screen fails, so any trouble reads as "no VPN". */
    fun active(context: Context): Boolean = runCatching {
        val cm = context.getSystemService(ConnectivityManager::class.java)
        cm?.getNetworkCapabilities(cm.activeNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_VPN) == true
    }.getOrDefault(false)

    const val HINT = "A VPN is on: it may keep the other device from reaching this one. Exclude K7 REC from the VPN, or turn it off while you use this."
}
