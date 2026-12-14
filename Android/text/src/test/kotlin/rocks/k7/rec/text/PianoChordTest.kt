// Ported from RehearsalText's PianoChordTests.swift.
package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class PianoChordTest {
    @Test fun aTriadIsInRootPositionWithOneThreeFive() {
        assertEquals(PianoVoicing(listOf(0, 4, 7), listOf(1, 3, 5), null), PianoChord.voicing("C"))
        assertEquals(listOf(9, 12, 16), PianoChord.voicing("Am")?.keys)
        assertEquals(listOf(6, 9, 12), PianoChord.voicing("F#dim")?.keys)
    }

    @Test fun aSeventhTakesFourKeysAndFingers() {
        assertEquals(PianoVoicing(listOf(7, 11, 14, 17), listOf(1, 2, 3, 5), null), PianoChord.voicing("G7"))
        assertEquals(listOf(10, 14, 17, 21), PianoChord.voicing("BbΔ")?.keys)
    }

    @Test fun aSlashChordGivesTheLeftHandItsBass() {
        val v = PianoChord.voicing("D/F#")
        assertEquals(6, v?.bass)
        assertEquals(listOf(14, 18, 21), v?.keys)
    }

    @Test fun aThirteenthReachesAboveTheOctave() {
        assertEquals(listOf(9, 13, 19, 23, 30), PianoChord.voicing("A13")?.keys)
    }

    @Test fun anUnknownQualityFallsBackToItsTriadAndNoChordToNull() {
        assertEquals(listOf(4, 7, 11), PianoChord.voicing("Em7(11)")?.keys)
        assertNull(PianoChord.voicing("Hello"))
        assertNull(PianoChord.voicing("N.C."))
    }

    @Test fun aWhiteKeyIsNamedByItsLetter() {
        assertEquals(listOf("C", "D", "E", "F", "G", "A", "B", "B", "C"), listOf(0, 2, 4, 5, 7, 9, 11, -1, 12).map(PianoChord::whiteName))
        assertEquals(null, PianoChord.whiteName(1))
    }
}
