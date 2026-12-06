package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SongTextTest {
    @Test fun transposingMovesChordsAndInlineChordsButNotWordsOrSections() {
        val lines = SongText.displayLines("[Verse]\nC   G\n[C]hello [G]world\nplain", 2)
        assertEquals(ParsedLine.Section("Verse"), lines[0])
        assertEquals(ParsedLine.Chords("D   A"), lines[1])
        assertEquals(ParsedLine.Lyrics(listOf(Segment("D", "hello "), Segment("A", "world"))), lines[2])
        assertEquals(ParsedLine.Lyrics(listOf(Segment(null, "plain"))), lines[3])
    }

    @Test fun theActiveLineIsTheLastTimedOneReached() {
        val text = "{{00:05.00}} a\nb\n{{00:20.00}} c"
        assertNull(SongText.activeLine(text, 1.0))
        assertEquals(0, SongText.activeLine(text, 10.0))
        assertEquals(2, SongText.activeLine(text, 25.0))
    }

    @Test fun anUntimedTakeSpreadsSungLinesAndTreatsAChordLineWithItsWordsAsOne() {
        val text = "[Verse]\nAm\nwords one\nG\nwords two"
        assertEquals(1 to false, SongText.takeLine(text, 0.0, 100.0))
        assertEquals(3 to false, SongText.takeLine(text, 99.0, 100.0))
        assertNull(SongText.takeLine(text, 5.0, 0.0))
    }

    @Test fun aTapOnATimedLineSeeksALeadEarlyAndNeverBeforeTheStart() {
        val text = "{{00:00.50}} a\nplain\n{{00:20.00}} c"
        assertEquals(19.0, SongText.seekTime(2, text, 1.0))
        assertEquals(0.0, SongText.seekTime(0, text, 1.0))
        assertNull(SongText.seekTime(1, text, 1.0), "an untimed line seeks nowhere")
    }

    @Test fun aTimedTakeIsFollowedByItsCodes() {
        assertEquals(0 to true, SongText.takeLine("{{00:01.00}} a\nb", 3.0, 100.0))
    }

    @Test fun chordRunsKeepTheColumnsBetweenChords() {
        assertEquals(
            listOf(ChordRun("Am", true), ChordRun("   ", false), ChordRun("G", true), ChordRun("  x2", false)),
            // "x2" is not a chord, so it joins the spaces before it.
            SongText.chordRuns("Am   G  x2"),
        )
    }

    @Test fun diagramChordsAreMovedUniqueAndOnlyChords() {
        assertEquals(listOf("D", "A", "Bm"), SongText.diagramChords("C G\nAm", "[C]x", 2))
    }

    @Test fun aWordedHeaderFoldsAwayAndAnUnwordedOneDoesNot() {
        val withTitle = Tablature.parse("My riff\ne|--0--|-----|\nB|--1--|-----|")
        val (header, body) = SongText.tabParts(withTitle)
        assertEquals(listOf(TabNode.Text("My riff")), header)
        assertTrue(body.first() is TabNode.System)
        val bare = Tablature.parse("\ne|--0--|-----|")
        assertEquals(emptyList(), SongText.tabParts(bare).first)
        assertEquals(bare, SongText.tabParts(bare).second)
    }

    @Test fun systemsWithOnlyBlankLinesBetweenThemAreGathered() {
        val sys = "e|--0--|\nB|--1--|"
        val blocks = SongText.tabBlocks(Tablature.parse("$sys\n\n$sys\nthen text\n$sys"))
        assertEquals(3, blocks.size)
        assertEquals(2, (blocks[0] as TabBlock.Systems).systems.size)
        assertEquals(TabBlock.Node(TabNode.Text("then text")), blocks[1])
        assertEquals(1, (blocks[2] as TabBlock.Systems).systems.size)
    }

    @Test fun aSystemIsSpokenStringByString() {
        val s = (Tablature.parse("e|--0--2--|\nB|--1-----|")[0] as TabNode.System).system
        assertEquals("e 0 2, B 1", SongText.tabSpoken(s))
    }
}
