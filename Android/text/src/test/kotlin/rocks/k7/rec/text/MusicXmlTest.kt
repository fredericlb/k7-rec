// Ported from MusicXMLTests.swift: a sheet's kind, a score's parts, one part cut out, an .mxl opened to its score.
package rocks.k7.rec.text

import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class MusicXmlTest {
    private val score = """
        <score-partwise><part-list>
        <part-group type="start" number="1"/>
        <score-part id="P1"><part-name>Piano &amp; Voice</part-name></score-part>
        <score-part id="P2"><part-name></part-name></score-part>
        <part-group type="stop" number="1"/>
        </part-list>
        <part id="P1"><measure number="1">one</measure></part>
        <part id="P2"><measure number="1">two</measure></part>
        </score-partwise>
    """.trimIndent()

    private fun zip(files: List<Triple<String, String, Boolean>>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z ->
            for ((name, text, deflate) in files) {
                val bytes = text.toByteArray()
                val e = ZipEntry(name)
                if (!deflate) {
                    e.method = ZipEntry.STORED
                    e.size = bytes.size.toLong()
                    e.compressedSize = bytes.size.toLong()
                    e.crc = java.util.zip.CRC32().also { it.update(bytes) }.value
                }
                z.putNextEntry(e)
                z.write(bytes)
                z.closeEntry()
            }
        }
        return out.toByteArray()
    }

    @Test fun theKindIsToldByTheExtension() {
        assertEquals(SheetKind.Pdf, SheetKind.of("/a/b.PDF"))
        assertEquals(SheetKind.Score, SheetKind.of("b.mxl"))
        assertEquals(SheetKind.Score, SheetKind.of("b.musicxml"))
        assertEquals(SheetKind.Score, SheetKind.of("b.xml"))
        assertEquals(SheetKind.Image, SheetKind.of("b.jpg"))
        assertEquals(SheetKind.Image, SheetKind.of("noextension"))
    }

    @Test fun partsAreNamedAndAnUnnamedOneIsNumbered() {
        assertEquals(listOf(MusicXml.Part("P1", "Piano & Voice"), MusicXml.Part("P2", "Part 2")), MusicXml.parts(score))
    }

    @Test fun keepingAPartDropsTheOthersAndTheirBracket() {
        val kept = MusicXml.keepPart(score, 1)
        assertEquals(listOf("P2"), MusicXml.parts(kept).map { it.id })
        assertTrue(kept.contains("two"))
        assertFalse(kept.contains("one"))
        assertFalse(kept.contains("part-group"))
    }

    @Test fun anIndexOutOfRangeKeepsTheWholeFile() {
        assertEquals(score, MusicXml.keepPart(score, 5))
    }

    @Test fun plainTextIsReadAsIsAndABomIsDropped() {
        assertEquals(score, MusicXml.text(score.toByteArray()))
        assertEquals(score, MusicXml.text(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + score.toByteArray()))
    }

    @Test fun anMxlIsOpenedToTheScoreItsContainerNames() {
        val container = """<container><rootfiles><rootfile full-path="music/song.musicxml"/></rootfiles></container>"""
        val data = zip(listOf(Triple("META-INF/container.xml", container, false), Triple("other.xml", "<no/>", true), Triple("music/song.musicxml", score, true)))
        assertEquals(score, MusicXml.text(data))
    }

    @Test fun anMxlWithoutAContainerIsReadByItsOneScore() {
        assertEquals(score, MusicXml.text(zip(listOf(Triple("song.xml", score, false)))))
    }

    @Test fun anMxlWithNoScoreSaysSo() {
        assertFailsWith<MusicXml.Failure> { MusicXml.text(zip(listOf(Triple("readme.txt", "hi", false)))) }
    }

    @Test fun bytesThatAreNotTextAreRefused() {
        assertFailsWith<MusicXml.Failure> { MusicXml.text(byteArrayOf(0x80.toByte(), 0x81.toByte(), 0xFF.toByte(), 0x00)) }
    }
}

class ScoreViewTest {
    @Test fun theZoomWalksItsLadder() {
        assertEquals(0.75, ScoreView.zoomStep(0.5, 1))
        assertEquals(0.5, ScoreView.zoomStep(0.6, -1))
        assertEquals(2.0, ScoreView.zoomStep(2.0, 1))
        assertEquals(1.0, ScoreView.openingScale(390f))
        assertEquals(1.25, ScoreView.openingScale(800f))
        assertEquals(1.5, ScoreView.openingScale(1200f))
        assertEquals("♭3", ScoreView.formatTranspose(-3))
        assertEquals("0", ScoreView.formatTranspose(0))
    }
}
