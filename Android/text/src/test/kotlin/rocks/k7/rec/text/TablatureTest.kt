// Ported from RehearsalText's TablatureTests.swift (itself packages/tablature/src/tab.test.ts).
package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

private fun firstSystem(nodes: List<TabNode>): TabSystem? =
    nodes.firstNotNullOfOrNull { (it as? TabNode.System)?.system }

private fun systems(nodes: List<TabNode>): List<TabSystem> = nodes.mapNotNull { (it as? TabNode.System)?.system }

class LooksLikeTabLineTest {
    @Test fun acceptsRealTabLines() {
        for (l in listOf(
            "e|--0--2--3--|", "G|-0-2-0-h2-|", "|---5---7---|", "D|--12--10--|",
            "--4-----------4-----------4-----------4L----4-------|",
            "-----2-----------4----------|--2s-4g-5-------|",
        )) assertTrue(Tablature.looksLikeTabLine(l), l)
    }

    @Test fun rejectsProseChordsAndSections() {
        for (l in listOf("Hello darkness my old friend", "C   G   Am   F", "[Verse 1]", "Chorus:")) {
            assertFalse(Tablature.looksLikeTabLine(l), l)
        }
    }

    @Test fun aChordLineIsNotTab() {
        assertFalse(Tablature.looksLikeTabLine("C   G   Am   F"))
        assertFalse(Tablature.looksLikeTabLine("Bridge"))
    }
}

class ParseTablatureTest {
    private val tab = listOf(
        "[Intro]", "e|--0--2--3--|", "B|--1--1--0--|", "G|--0--2--0--|", "D|--2--2--0--|",
        "A|--3-----2--|", "E|--------3--|", "", "let ring",
    ).joinToString("\n")

    @Test fun groupsSixStringLinesIntoOneSystem() {
        val s = firstSystem(Tablature.parse(tab))
        assertEquals(6, s?.strings?.size)
        assertEquals("e", s?.strings?.get(0)?.label)
    }

    @Test fun classifiesSectionEmptyAndTextAroundTheSystem() {
        val nodes = Tablature.parse(tab)
        assertEquals(TabNode.Section("Intro"), nodes[0])
        assertTrue(nodes.contains(TabNode.Empty))
        assertEquals(TabNode.Text("let ring"), nodes.last())
    }

    @Test fun placesMultiDigitFretsAndCollectsBars() {
        val s = firstSystem(Tablature.parse("D|--12--10--|"))
        val frets = s?.strings?.get(0)?.events?.filter { it.kind == TabEvent.Kind.FRET }
        assertEquals(listOf("12", "10"), frets?.map { it.text })
        assertEquals(3, frets?.get(0)?.col)
        assertTrue((s?.bars?.size ?: 0) > 0)
    }

    @Test fun keepsStandardTuningWholeDespiteDuplicateELabels() {
        val text = listOf(
            "E |--------------------|", "B |--------3-----2-----|", "G |--------4-----4-----|",
            "D |-----4--------5-----|", "A |--2--------2--------|", "E |--------2-----------|",
        ).joinToString("\n")
        val all = systems(Tablature.parse(text))
        assertEquals(1, all.size)
        assertEquals(6, all.first().strings.size)
    }

    @Test fun labelLessStringsWithLAndGAreOneSystem() {
        val text = listOf(
            "--3-----------------------0-----------3L----3--2----|",
            "--4-----------4-----------4-----------4L----4-------|",
            "--------4-------------------------------------------|",
            "--2-----------------------------2-------------------|",
            "--------------------------2-------------------------|",
            "--0-----------2-------------------------------------|",
        ).joinToString("\n")
        val all = systems(Tablature.parse(text))
        assertEquals(1, all.size)
        assertEquals(6, all.first().strings.size)
    }

    @Test fun parsesTheRealWorldExampleIntoFiveSystemsNoText() {
        val text = listOf(
            "E |----------------------------|----------------------------|",
            "B |--------3-----------2-------|--------0-----------2-------|",
            "G |--------4-----------4-------|--------0-----------2-------|",
            "D |-----4--------------5-------|--------2-----------2-------|",
            "A |--2--------------2----------|-----2-----------4----------|",
            "E |--------------2-------------|--0-----------2-------------|",
            "",
            "----------------------------------------------------|",
            "--3-----------------------0-----------3L----3--2----|",
            "--4-----------4-----------4-----------4L----4-------|",
            "--------4-------------------------------------------|",
            "--2-----------------------------2-------------------|",
            "--------------------------2-------------------------|",
            "",
            "--0-----------2-------------|----------------|",
            "-----------3----------------|--3--5--7--5----|",
            "--------------------2-------|--4--6--7--6----|",
            "--------4-----------2-------|--------5-------|",
            "-----2-----------4----------|--2s-4g-5-------|",
            "--0-----------2-------------|----------------|",
            "",
            "-----------------------0--------------0g------------|",
            "--5-----------3L----3--2--2-----------2g------------|",
            "--6-----------4L----4-----3-------------------------|",
            "--------------------------------4g------------------|",
            "--------------------------1-------------------------|",
            "--0-----------2L----2-------------------------------|",
            "",
            "--------------------3-----------------2-----3-------|",
            "--3-----------------3-----3-------------------------|",
            "--4-----------4--------6--6g------------------------|",
            "--------4-----------------------4-------------------|",
            "--2-------------------------------------------------|",
            "--------------------------3-------------------------|",
        ).joinToString("\n")
        val nodes = Tablature.parse(text)
        val all = systems(nodes)
        assertEquals(5, all.size)
        assertTrue(all.all { it.strings.size == 6 })
        assertFalse(nodes.any { it is TabNode.Text })
    }

    @Test fun capturesTechniquesAsNonFretEvents() {
        val s = firstSystem(Tablature.parse("G|-0-2-0h2-|"))
        assertTrue(s?.strings?.get(0)?.events?.any { it.kind == TabEvent.Kind.TECHNIQUE && it.text == "h" } == true)
    }

    private val sideBySide = listOf(
        "e -------------------------------       e ----------------------------|",
        "b -------------------------------       b ---------0------------------|",
        "f#----------------3-----------3--       f#---------0---0--------------|",
        "d --------0--(0)--------0--(0)---       d -------4---4----------4-----|",
        "a ----4h5---5-------4h5---5-----0       a -2---2----------0h2-2---0---|",
        "D -0-----------------------------  x2   D --------------------------4-|  let ring",
        "Then the verse",
        "e ------------------------------|",
        "b ------------------------------|",
    ).joinToString("\n")

    @Test fun splitsSystemsWrittenSideBySideIntoOneAfterTheOther() {
        val all = systems(Tablature.parse(sideBySide))
        assertEquals(3, all.size)
        val labels = listOf("e", "b", "f#", "d", "a", "D")
        assertEquals(labels, all[0].strings.map { it.label })
        assertEquals(labels, all[1].strings.map { it.label })
        assertEquals(9, all[1].strings[1].events.first().col, "the second system's columns start at its own label")
    }

    @Test fun wordsAfterAPieceStayOnItsStringEvenBetweenTwoSystems() {
        val all = systems(Tablature.parse(sideBySide))
        assertEquals(listOf("", "", "", "", "", "x2"), all[0].comments)
        assertEquals(listOf("", "", "", "", "", "let ring"), all[1].comments)
        assertEquals(listOf("", ""), all[2].comments)
    }

    @Test fun textBetweenTwoSystemsIsKept() {
        assertTrue(Tablature.parse(sideBySide).contains(TabNode.Text("Then the verse")))
    }

    @Test fun repeatSignsAreTabNotWords() {
        val all = systems(Tablature.parse(listOf(
            "e ------------------------------::----------------::",
            "D -7---------------7------------::-7--------------:: (bits within the dots x2)",
        ).joinToString("\n")))
        assertEquals(1, all.size)
        assertEquals(listOf("", "(bits within the dots x2)"), all[0].comments)
        assertEquals(50, all[0].cols, "the repeat signs are inside the system, not its comment")
    }
}
