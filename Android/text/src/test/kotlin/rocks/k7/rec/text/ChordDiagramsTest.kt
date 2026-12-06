package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class ChordDiagramsTest {
    private fun entry(suffix: String, vararg frets: Int, base: Int = 1) =
        mapOf("suffix" to suffix, "positions" to listOf(mapOf("frets" to frets.toList(), "fingers" to List(frets.size) { 0 }, "baseFret" to base, "barres" to emptyList<Int>())))

    private val db = ChordDiagrams.from(
        mapOf("chords" to mapOf(
            "C" to listOf(entry("major", -1, 3, 2, 0, 1, 0), entry("minor", -1, 3, 1, 0, 1, 3), entry("7", -1, 3, 2, 3, 1, 0), entry("/E", 0, 3, 2, 0, 1, 0)),
            "Csharp" to listOf(entry("major", -1, 4, 3, 1, 2, 1, base = 4)),
            "A" to listOf(entry("minor", -1, 0, 2, 2, 1, 0), entry("major", -1, 0, 2, 2, 2, 0)),
        )),
    )

    @Test fun exactQualityThenAliasThenTheBareTriad() {
        assertEquals(listOf(-1, 3, 2, 0, 1, 0), db.fingering("C")?.frets)
        assertEquals(listOf(-1, 3, 1, 0, 1, 3), db.fingering("Cm")?.frets)
        assertEquals(listOf(-1, 3, 2, 3, 1, 0), db.fingering("C7")?.frets)
        assertEquals(listOf(-1, 3, 1, 0, 1, 3), db.fingering("Cm9")?.frets, "an unknown minor quality falls back on the minor triad")
        assertEquals(listOf(-1, 3, 2, 0, 1, 0), db.fingering("Cmaj13")?.frets, "and any other on the major one")
    }

    @Test fun aSlashChordUsesItsOwnFormWhenTheDatabaseHasOne() {
        assertEquals(listOf(0, 3, 2, 0, 1, 0), db.fingering("C/E")?.frets)
        assertEquals(listOf(-1, 3, 2, 0, 1, 0), db.fingering("C/G")?.frets)
    }

    @Test fun enharmonicRootsShareTheSameShapeAndAFlatRootIsFolded() {
        assertEquals(4, db.fingering("Db")?.baseFret)
        assertEquals(4, db.fingering("C♯")?.baseFret)
    }

    @Test fun whatIsNotAChordOrIsNotInTheDataHasNoDiagram() {
        assertNull(db.fingering("Hello"))
        assertNull(db.fingering("N.C."))
        assertNull(db.fingering("F"))
        assertNull(ChordDiagrams.from(null).fingering("C"))
    }
}
