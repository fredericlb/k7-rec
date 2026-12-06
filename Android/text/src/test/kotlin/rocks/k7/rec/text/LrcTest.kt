// Ported from RehearsalText's LrcTests.swift (itself packages/lyrics/src/lrc.test.ts); every case is a case here.
package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail

private val lrcSample = """
[ar:Nina Simone]
[ti:Sinnerman]
[00:12.50]Oh sinnerman, where you gonna run to?
[00:18.00]Where you gonna run to?
[00:24.25]All on that day
""".trimIndent() + "\n"

class ParseLrcTest {
    @Test fun readsTimedLinesInOrderIgnoringHeaderTags() {
        assertEquals(
            listOf(
                LrcLine(12.5, "Oh sinnerman, where you gonna run to?"),
                LrcLine(18.0, "Where you gonna run to?"),
                LrcLine(24.25, "All on that day"),
            ),
            LRC.parse(lrcSample),
        )
    }

    @Test fun repeatsMultiStampLinesAndDropsWordStamps() {
        assertEquals(
            listOf(LrcLine(30.0, "Chorus line"), LrcLine(70.0, "Chorus line")),
            LRC.parse("[00:30.00][01:10.00]Chorus <00:30.50>line"),
        )
    }

    @Test fun positiveOffsetIsSooner() {
        assertTrue(Math.abs(LRC.parse("[offset:+500]\n[00:10.00]Hi")[0].t - 9.5) < 1e-9)
    }
}

class NormalizeTest {
    @Test fun withoutAccentsCaseOrPunctuation() {
        assertEquals("ou sont ils", LRC.normalizeLine("  Où, sont-ils ?! "))
    }

    @Test fun keepsOnlySungLines() {
        val sheet = "[Verse]\nC      G\n[C]Oh sinner[G]man\n\nAll on that day"
        assertEquals(
            listOf(SungLine(2, "oh sinnerman"), SungLine(4, "all on that day")), LRC.lyricLines(sheet),
        )
    }
}

class AlignLinesTest {
    @Test fun keepsOrderSoARepeatedChorusPairsWithItsOwn() {
        val a = listOf("verse one", "chorus", "verse two", "chorus")
        val pairs = LineAlign.alignLines(a, a, 0.7)
        assertEquals(listOf(0, 1, 2, 3), pairs.map { it.first })
        assertEquals(listOf(0, 1, 2, 3), pairs.map { it.second })
    }

    @Test fun pairsTyposAndSkipsOneSidedLines() {
        val a = listOf("where you gonna run to", "an extra ad lib", "all on that day")
        val b = listOf("where you gona run to", "all on that day")
        val pairs = LineAlign.alignLines(a, b, 0.7)
        assertEquals(listOf(0, 2), pairs.map { it.first })
        assertEquals(listOf(0, 1), pairs.map { it.second })
    }
}

private data class Timed(val lyrics: String, val placed: Int, val total: Int)

private fun timed(lyrics: String, lrc: String = lrcSample): Timed {
    val r = LRC.merge(lyrics, lrc) as? LrcTimecoding.Ok ?: fail("no timing")
    return Timed(r.lyrics, r.placed, r.total)
}

class TimeLyricsTest {
    @Test fun putsCodesInFrontAndChangesNothingElse() {
        val sheet = listOf(
            "[Verse]", "      C              G", "Oh sinnerman where you gonna run to",
            "Where you gona run to", "", "All on that day",
        ).joinToString("\n")
        val r = timed(sheet)
        assertEquals(
            listOf(
                "[Verse]", "      C              G",
                "{{00:12.50}} Oh sinnerman where you gonna run to",
                "{{00:18.00}} Where you gona run to", "", "{{00:24.25}} All on that day",
            ),
            r.lyrics.jsLines,
        )
        assertEquals(sheet, LyricsTiming.withoutTimecodes(r.lyrics))
        assertTrue(r.placed == 3 && r.total == 3)
    }

    @Test fun neverTimesChordTabOrSection() {
        val sheet = listOf("[Oh sinnerman]", "C**", "e|---0---2---|", "Oh sinnerman where you gonna run to")
            .joinToString("\n")
        val out = timed(sheet).lyrics.jsLines
        assertEquals(listOf("[Oh sinnerman]", "C**", "e|---0---2---|"), out.subList(0, 3))
        assertEquals("{{00:12.50}} Oh sinnerman where you gonna run to", out[3])
    }

    @Test fun keepsOrder() {
        val sheet = "All on that day\nOh sinnerman where you gonna run to\nWhere you gonna run to"
        val out = timed(sheet).lyrics.jsLines
        assertEquals("All on that day", out[0])
        assertTrue(out[1].startsWith("{{00:12.50}} "))
        assertTrue(out[2].startsWith("{{00:18.00}} "))
    }

    @Test fun oneSheetLineSungAsTwoGetsTheFirstTime() {
        val lrc = "[00:12.00]But I've got an angry heart\n[00:14.00]Filled with cancers and poppy tarts"
        val r = timed("But I've got an angry heart, filled with cancers and poppy tarts.", lrc)
        assertEquals("{{00:12.00}} But I've got an angry heart, filled with cancers and poppy tarts.", r.lyrics)
        assertEquals(2, r.placed)
    }

    @Test fun twoSheetLinesSungAsOneGiveItToTheFirst() {
        val lrc = "[01:10.00]If we could just get the braves to get out of bed in the morning"
        val sheet = "If we could just get the braves to get out of\n              C**\nbed in the morning."
        assertEquals(
            listOf(
                "{{01:10.00}} If we could just get the braves to get out of", "              C**",
                "bed in the morning.",
            ),
            timed(sheet, lrc).lyrics.jsLines,
        )
    }

    @Test fun leavesUnresembledLinesUntimed() {
        val out = timed("Oh sinnerman where you gonna run to\nsome ad lib nobody wrote down").lyrics.jsLines
        assertEquals("some ad lib nobody wrote down", out[1])
    }

    @Test fun replacesExistingCodes() {
        val once = timed("Oh sinnerman where you gonna run to").lyrics
        assertEquals(once, timed(once).lyrics)
        assertEquals(once, timed("{{03:33}} Oh sinnerman where you gonna run to").lyrics)
    }

    @Test fun writesFetchedLinesWhenNoLyrics() {
        assertEquals(
            "{{00:12.50}} Oh sinnerman, where you gonna run to?\n{{00:18.00}} Where you gonna run to?\n{{00:24.25}} All on that day",
            timed("").lyrics,
        )
    }

    @Test fun refusesLrcWithNoTimedLine() {
        assertEquals(LrcTimecoding.Empty, LRC.merge("la", "no stamps here"))
    }
}

class WithoutTimecodesTest {
    @Test fun takesCodesOffLeavesTheRest() {
        val sheet = "[Verse]\n      C     G   \n{{00:12.50}} Oh sinnerman\nWhere {{01:05}}"
        assertEquals("[Verse]\n      C     G   \nOh sinnerman\nWhere", LyricsTiming.withoutTimecodes(sheet))
    }
}

class TimecodesByLineTest {
    @Test fun readsEachLinesCodeByIndex() {
        val text = "[Verse]\nC\n{{00:12.50}} Oh sinnerman\nWhere you gonna run to {{01:05}}"
        assertEquals(listOf(LineTime(2, 12.5), LineTime(3, 65.0)), LyricsTiming.byLine(text))
        assertTrue(LyricsTiming.hasTimecodes(text))
        assertTrue(!LyricsTiming.hasTimecodes("Oh sinnerman"))
    }

    @Test fun aCodeDoesNotMakeALineSomethingElse() {
        assertEquals(listOf(SungLine(0, "oh sinnerman")), LRC.lyricLines("{{00:12.50}} Oh sinnerman"))
    }
}

class StoredTimingTest {
    @Test fun keepsUnchangedLinesAfterAnEditAndFollowsThePlayhead() {
        val parsed = LRC.parse(lrcSample)
        val lyrics = parsed.joinToString("\n") { it.text }
        val timings = parsed.mapIndexed { i, l -> StoredTiming(i, LRC.normalizeLine(l.text), l.t) }
        val edited = "Intro line\n$lyrics".replace("All on that day", "All on this day")
        val byLine = LyricsTiming.fromStored(edited, timings)
        assertEquals(listOf(LineTime(1, 12.5), LineTime(2, 18.0)), byLine)
        assertEquals(null, LyricsTiming.lineAt(byLine, 5.0))
        assertEquals(1, LyricsTiming.lineAt(byLine, 15.0))
        assertEquals(2, LyricsTiming.lineAt(byLine, 60.0))
    }
}

class TimeFromSheetTest {
    private val lyrics = listOf(
        "{{00:12.50}} Oh sinnerman, where you gonna run to?", "{{00:18.00}} Where you gonna run to?",
        "{{00:24.00}} All on that day",
    ).joinToString("\n")

    @Test fun givesChordsTheTimesTheLyricsCarry() {
        val chords = listOf(
            "Am            G", "Oh sinnerman, where you gonna run to?", "Am", "Where you gonna run to",
            "[Am]All on [G]that day",
        ).joinToString("\n")
        val r = LRC.mergeTimedSheet(chords, lyrics) as? LrcTimecoding.Ok ?: fail("no timing")
        assertEquals(3, r.placed)
        assertEquals(
            listOf(
                "Am            G", "{{00:12.50}} Oh sinnerman, where you gonna run to?", "Am",
                "{{00:18.00}} Where you gonna run to", "{{00:24.00}} [Am]All on [G]that day",
            ),
            r.lyrics.jsLines,
        )
    }

    @Test fun timingAgainChangesNothing() {
        val first = LRC.mergeTimedSheet("All on that day", lyrics) as? LrcTimecoding.Ok ?: fail("no timing")
        val again = LRC.mergeTimedSheet(first.lyrics, lyrics) as? LrcTimecoding.Ok ?: fail("no timing")
        assertEquals("{{00:24.00}} All on that day", again.lyrics)
    }

    @Test fun lyricsWithNoCodeTimeNothing() {
        assertEquals(LrcTimecoding.Empty, LRC.mergeTimedSheet("All on that day", "All on that day"))
    }
}

class FormatTimecodeTest {
    @Test fun nonFiniteAndHugeSecondsDoNotTrap() {
        assertEquals("{{00:00.00}}", LyricsTiming.format(Double.NaN))
        assertEquals("{{00:00.00}}", LyricsTiming.format(Double.POSITIVE_INFINITY))
        assertEquals("{{00:00.00}}", LyricsTiming.format(Double.NEGATIVE_INFINITY))
        assertTrue(LyricsTiming.format(1e300).isNotEmpty())
    }
}
