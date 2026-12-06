package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class TakeTextTest {
    @Test fun theClockRoundsDownAndNeverShowsGarbage() {
        assertEquals("0:00", TakeText.clock(0.0))
        assertEquals("1:05", TakeText.clock(65.9))
        assertEquals("0:00", TakeText.clock(Double.NaN))
        assertEquals("0:00", TakeText.clock(-3.0))
    }

    @Test fun unnamedHighlightsAndMarkersGetTheirDefaults() {
        assertEquals("Highlight 1:05", TakeText.highlightTitle("  ", 65.0))
        assertEquals("Bridge", TakeText.highlightTitle(" Bridge ", 65.0))
        assertEquals("Marker", TakeText.markerNote(""))
        assertEquals("Count in", TakeText.markerNote("Count in"))
    }

    @Test fun peaksTakeTheLoudestOfEachShare() {
        assertEquals(listOf(0.5f, 0.9f), TakeText.peaks(listOf(0.1f, 0.5f, 0.2f, 0.9f), 2))
        assertEquals(4, TakeText.peaks(listOf(0.3f), 4).size, "fewer samples than bars still fills every bar")
        assertTrue(TakeText.peaks(emptyList(), 4).isEmpty())
    }
}
