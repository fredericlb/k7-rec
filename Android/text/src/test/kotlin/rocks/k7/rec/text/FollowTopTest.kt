package rocks.k7.rec.text

import kotlin.test.assertEquals
import org.junit.Test

class FollowTopTest {
    @Test fun theChordsOverTheSungLineStayWithIt() {
        val lines = listOf(ParsedLine.Section("Verse"), ParsedLine.Chords("C  G"), ParsedLine.Lyrics(emptyList()), ParsedLine.Lyrics(emptyList()))
        assertEquals(listOf(0, 1, 1, 3, 9), listOf(0, 1, 2, 3, 9).map { ChordSheet.topLine(it, lines) })
    }
}
