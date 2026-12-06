// DeviceCert.kt: this install's self-signed TLS certificate, made by the Android keystore, which keeps the key.
// What a reader gets wrong: the phone is trusted by FINGERPRINT (docs/push.md), so no authority is involved.
package rocks.k7.rec.android

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.spec.ECGenParameterSpec
import java.util.Date
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.security.auth.x500.X500Principal

object DeviceCert {
    private const val ALIAS = "k7rec-receiver-v2"
    private const val OLD_ALIAS = "k7rec-receiver"

    private fun keyStore(): KeyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

    private fun ensure(ks: KeyStore) {
        if (ks.containsAlias(ALIAS)) return
        if (ks.containsAlias(OLD_ALIAS)) ks.deleteEntry(OLD_ALIAS)
        val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            // NONE: Conscrypt hands the keystore a finished digest to sign, which a key limited to SHA-2 refuses.
            .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA384, KeyProperties.DIGEST_SHA512)
            .setCertificateSubject(X500Principal("CN=K7 REC receiver"))
            .setCertificateNotBefore(Date(System.currentTimeMillis() - 24L * 3600 * 1000))
            .setCertificateNotAfter(Date(System.currentTimeMillis() + 20L * 365 * 24 * 3600 * 1000))
            .build()
        KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").apply { initialize(spec) }.generateKeyPair()
    }

    /** SHA-256 of the DER certificate: the 32 bytes the iPhone pins and the pairing proof covers. */
    fun fingerprint(): ByteArray {
        val ks = keyStore().also { ensure(it) }
        return MessageDigest.getInstance("SHA-256").digest(ks.getCertificate(ALIAS).encoded)
    }

    fun sslContext(): SSLContext {
        val ks = keyStore().also { ensure(it) }
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply { init(ks, null) }
        return SSLContext.getInstance("TLS").apply { init(kmf.keyManagers, null, null) }
    }
}
