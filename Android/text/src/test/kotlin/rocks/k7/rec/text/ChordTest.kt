// Ported from RehearsalText's ChordTests.swift (itself packages/lyrics/src/chords.test.ts); every case is a case here.
package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class IsChordTest {
    @Test fun acceptsCommonSpellings() {
        for (c in listOf("C", "Am", "C#m7", "Bb", "G/B", "Cmaj7", "Dsus4", "F#m7b5", "N.C.")) assertTrue(Chord.isChord(c), c)
    }

    @Test fun acceptsAQualityAfterANumber() {
        for (c in listOf("A7sus4", "C9sus4", "D7add11", "E7sus2/B")) assertTrue(Chord.isChord(c), c)
        assertEquals(
            ParsedLine.Chords("Em7   G    Dsus4   A7sus4"), ChordSheet.parse("Em7   G    Dsus4   A7sus4")[0],
        )
    }

    @Test fun rejectsOrdinaryWords() {
        for (w in listOf("Hello", "Verse", "Bad", "Cage", "Fed", "the", "Chorus", "Dad", "Add", "Ada", "Base", "Gasp")) {
            assertFalse(Chord.isChord(w), w)
        }
    }
}

class ParseChordSheetTest {
    @Test fun classifiesSectionHeaders() {
        assertEquals(ParsedLine.Section("Verse 1"), ChordSheet.parse("[Verse 1]")[0])
        assertEquals(ParsedLine.Section("Chorus"), ChordSheet.parse("(Chorus)")[0])
        assertEquals(ParsedLine.Section("Bridge"), ChordSheet.parse("Bridge:")[0])
    }

    @Test fun detectsChordsAboveLyrics() {
        assertEquals(ParsedLine.Chords("C       G   Am"), ChordSheet.parse("C       G   Am")[0])
    }

    @Test fun tokenizesInlineChords() {
        assertEquals(
            ParsedLine.Lyrics(listOf(Segment("C", "Hello darkness "), Segment("G", "my old friend"))),
            ChordSheet.parse("[C]Hello darkness [G]my old friend")[0],
        )
    }

    @Test fun leavesPlainLyricsUntouched() {
        assertEquals(ParsedLine.Lyrics(listOf(Segment(null, "just some words"))), ChordSheet.parse("just some words")[0])
    }

    @Test fun blankIsEmpty() {
        assertEquals(ParsedLine.Empty, ChordSheet.parse("")[0])
    }

    @Test fun honorsOverrideMarkers() {
        assertEquals(ParsedLine.Lyrics(listOf(Segment(null, "A"))), ChordSheet.parse("A %t")[0])
        assertEquals(ParsedLine.Chords("do re mi"), ChordSheet.parse("do re mi %c")[0])
    }

    @Test fun nonChordBracketsStayLiteral() {
        assertEquals(ParsedLine.Lyrics(listOf(Segment(null, "go [x2] on"))), ChordSheet.parse("go [x2] on")[0])
    }

    @Test fun crlfSplitsLines() {
        assertEquals(2, ChordSheet.parse("a\r\nb").size)
    }
}

class TransposeTest {
    @Test fun shiftsRootKeepsQuality() {
        assertEquals("D", Chord.transpose("C", 2))
        assertEquals("Bm7", Chord.transpose("Am7", 2))
        assertEquals("G#", Chord.transpose("A", -1))
    }

    @Test fun prefersFlatsWhenOriginalUsedOne() {
        assertEquals("C", Chord.transpose("Bb", 2))
        assertEquals("G", Chord.transpose("Ab", -1))
        assertEquals("B", Chord.transpose("Bb", 1))
        assertEquals("Db", Chord.transpose("Bb", 3))
    }

    @Test fun movesSlashBassToo() {
        assertEquals("A/C#", Chord.transpose("G/B", 2))
    }

    @Test fun wrapsAroundTheOctave() {
        assertEquals("C", Chord.transpose("B", 1))
        assertEquals("B", Chord.transpose("C", -1))
        assertEquals("C#", Chord.transpose("C", 13))
    }

    @Test fun leavesNonChordsAndZeroUnchanged() {
        assertEquals("Hello", Chord.transpose("Hello", 2))
        assertEquals("C", Chord.transpose("C", 0))
        assertEquals("N.C.", Chord.transpose("N.C.", 2))
    }

    @Test fun lineKeepsSpacing() {
        assertEquals("D   A   Bm", transposeLine("C   G   Am", 2))
        assertEquals("  D  A/C# ", transposeLine("  C  G/B ", 2))
        assertEquals("C", transposeLine("C", 0))
    }
}

class SplitChordTest {
    @Test fun splitsRootSuffixBass() {
        val a = Chord.parse("C#m7")
        assertEquals(Chord("C#", "m7", null), a)
        val b = Chord.parse("G/B")
        assertEquals(Chord("G", "", "B"), b)
        assertNull(Chord.parse("Hello"))
        assertEquals("G/B", b.toString())
    }
}

class CollectChordsTest {
    @Test fun uniqueInFirstSeenOrderAcrossBothFormats() {
        val text = listOf("C       G   Am", "[C]hello [G]world [Am]again", "C").joinToString("\n")
        assertEquals(listOf("C", "G", "Am"), ChordSheet.collectChords(text))
    }

    @Test fun ignoresSectionsAndPlainLyrics() {
        assertTrue(ChordSheet.collectChords("[Chorus]\njust words here").isEmpty())
    }
}

class TimecodeTextTest {
    @Test fun readWrittenTakenOff() {
        assertEquals(65.0, LyricsTiming.timecode("Oh sinnerman {{01:05}}"))
        assertNull(LyricsTiming.timecode("Oh sinnerman"))
        assertTrue(Math.abs((LyricsTiming.timecode("{{01:05.63}} Oh sinnerman") ?: 0.0) - 65.63) < 1e-9)
        assertEquals("{{01:05.63}}", LyricsTiming.format(65.63))
        assertEquals("{{100:05.00}}", LyricsTiming.format(6005.0))
        assertEquals("Oh sinnerman", LyricsTiming.strip("Oh sinnerman {{01:05}}"))
        assertEquals("Oh sinnerman", LyricsTiming.strip("{{01:05.63}} Oh sinnerman"))
        assertEquals("  Oh sinnerman", LyricsTiming.strip("  {{01:05.63}} Oh sinnerman"))
    }

    @Test fun neverShowOnTheSheetNorMakeAChordLine() {
        assertEquals(
            ParsedLine.Lyrics(listOf(Segment(null, "Am I blue"))), ChordSheet.parse("{{00:12.50}} Am I blue")[0],
        )
    }
}

class HandTypedTest {
    @Test fun tabFromLyric() {
        assertTrue(ChordSheet.isTabLine("e|-----0-----|"))
        assertTrue(ChordSheet.isTabLine("|--3--5--|"))
        assertFalse(ChordSheet.isTabLine("I could go - off - the | end"))
    }

    @Test fun readsEmphasisedChords() {
        assertTrue(ChordSheet.looseChordLine("C**"))
        assertTrue(ChordSheet.looseChordLine("C   G.  Am"))
        assertFalse(ChordSheet.looseChordLine("Can I go"))
        assertFalse(ChordSheet.looseChordLine(""))
    }
}
