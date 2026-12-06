package rocks.k7.rec.sync

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PairingTest {
    private val fingerprint = ByteArray(32) { it.toByte() }

    @Test fun theProofMatchesTheVectorOfDocsPush() {
        assertEquals("c20c6fe6afbb0d44764b3f820d38ccc80aa76058e6651c73698c7cc4c167b57a", Pairing.proof("123456", fingerprint))
    }

    @Test fun aGoodProofEarnsAUsableTokenOnceOnly() {
        val p = Pairing(fingerprint, MemoryTokenStore())
        val code = p.newCode()
        val token = assertNotNull(p.pair(Pairing.proof(code, fingerprint)))
        assertTrue(p.isAuthorized(token))
        assertNull(p.pair(Pairing.proof(code, fingerprint)), "a code works once")
        assertFalse(p.isAuthorized("00".repeat(32)))
        assertFalse(p.isAuthorized(null))
    }

    @Test fun aProofOverAnotherFingerprintFails() {
        val p = Pairing(fingerprint, MemoryTokenStore())
        val code = p.newCode()
        assertNull(p.pair(Pairing.proof(code, ByteArray(32) { 9 })))
    }

    @Test fun fiveWrongProofsLockTheCodeEvenForTheRightOne() {
        val p = Pairing(fingerprint, MemoryTokenStore())
        val code = p.newCode()
        repeat(Pairing.MAX_FAILURES) { assertNull(p.pair("00".repeat(32))) }
        assertNull(p.pair(Pairing.proof(code, fingerprint)))
        assertNull(p.code)
    }

    @Test fun noCodeMeansNoPairing() {
        assertNull(Pairing(fingerprint, MemoryTokenStore()).pair("00"))
    }

    @Test fun aClearedStoreForgetsTheDevices() {
        val store = MemoryTokenStore()
        val p = Pairing(fingerprint, store)
        val token = p.pair(Pairing.proof(p.newCode().also { }, fingerprint).let { _ -> Pairing.proof(p.code!!, fingerprint) })
        assertTrue(p.isAuthorized(token))
        store.clear()
        assertFalse(p.isAuthorized(token))
    }
}
