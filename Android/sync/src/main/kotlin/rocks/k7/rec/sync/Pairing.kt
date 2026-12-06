// Pairing.kt: the 6-digit code bound to the certificate, and the tokens it earns (docs/push.md).
// What a reader gets wrong: the proof is over the fingerprint the iPhone SAW; a man in the middle has another one.
package rocks.k7.rec.sync

import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/** The tokens paired devices hold, kept as hashes. */
interface TokenStore {
    fun hashes(): Set<String>
    fun add(hash: String)
    fun clear()
}

class MemoryTokenStore : TokenStore {
    private val set = LinkedHashSet<String>()
    override fun hashes() = set.toSet()
    override fun add(hash: String) { set += hash }
    override fun clear() = set.clear()
}

fun hex(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it) }

fun unhex(s: String): ByteArray? =
    if (s.length % 2 != 0 || !s.all { it.isDigit() || it.lowercaseChar() in 'a'..'f' }) null
    else ByteArray(s.length / 2) { s.substring(it * 2, it * 2 + 2).toInt(16).toByte() }

class Pairing(
    private val fingerprint: ByteArray,
    private val tokens: TokenStore,
    private val random: SecureRandom = SecureRandom(),
) {
    @Volatile var code: String? = null
        private set
    private var failures = 0

    companion object {
        const val MAX_FAILURES = 5

        /** HMAC-SHA256 keyed by the code's ASCII bytes over the fingerprint bytes, in hex. */
        fun proof(code: String, fingerprint: ByteArray): String {
            val mac = Mac.getInstance("HmacSHA256")
            mac.init(SecretKeySpec(code.toByteArray(Charsets.US_ASCII), "HmacSHA256"))
            return hex(mac.doFinal(fingerprint))
        }

        fun tokenHash(token: String): String = hex(MessageDigest.getInstance("SHA-256").digest(token.toByteArray()))
    }

    /** A fresh code, valid for one pairing; a locked or used code is replaced by calling this again. */
    @Synchronized
    fun newCode(): String {
        failures = 0
        return "%06d".format(random.nextInt(1_000_000)).also { code = it }
    }

    @Synchronized
    fun close() { code = null }

    /** The token a good proof earns, or null; a code works once and five wrong proofs lock it. */
    @Synchronized
    fun pair(proof: String): String? {
        val current = code ?: return null
        val expected = proof(current, fingerprint)
        if (!MessageDigest.isEqual(expected.toByteArray(), proof.lowercase().toByteArray())) {
            if (++failures >= MAX_FAILURES) code = null
            return null
        }
        code = null
        val token = hex(ByteArray(32).also { random.nextBytes(it) })
        tokens.add(tokenHash(token))
        return token
    }

    fun isAuthorized(token: String?): Boolean =
        token != null && tokenHash(token).let { h -> tokens.hashes().any { MessageDigest.isEqual(it.toByteArray(), h.toByteArray()) } }
}
