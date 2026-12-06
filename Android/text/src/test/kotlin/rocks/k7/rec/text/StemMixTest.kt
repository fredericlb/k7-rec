package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertContentEquals
import kotlin.test.assertEquals

class StemMixTest {
    @Test fun aStemPlaysAtItsLevelUnlessMutedAndASoloSilencesTheOthers() {
        var mix = StemMix()
        assertEquals(1f, mix.gain(Stem.Bass))
        mix = mix.withLevel(Stem.Bass, 0.4f).toggleMute(Stem.Drums)
        assertEquals(0.4f, mix.gain(Stem.Bass))
        assertEquals(0f, mix.gain(Stem.Drums))
        mix = mix.toggleSolo(Stem.Drums)
        assertEquals(1f, mix.gain(Stem.Drums), "a solo wins over a mute")
        assertEquals(0f, mix.gain(Stem.Bass))
        assertEquals(0f, mix.gain(Stem.Vocals))
        mix = mix.toggleSolo(Stem.Drums)
        assertEquals(0.4f, mix.gain(Stem.Bass))
    }

    @Test fun aLevelIsHeldBetweenZeroAndOne() {
        assertEquals(1f, StemMix().withLevel(Stem.Other, 3f).level(Stem.Other))
        assertEquals(0f, StemMix().withLevel(Stem.Other, -1f).level(Stem.Other))
    }

    @Test fun theSumWeightsAndClampsInsteadOfWrapping() {
        val a = shortArrayOf(1000, 30000, -30000, 5)
        val b = shortArrayOf(1000, 30000, -30000, 5)
        val out = ShortArray(4)
        StemMix.sum(listOf(a, b), floatArrayOf(1f, 0.5f), out, 4)
        assertContentEquals(shortArrayOf(1500, 32767, -32768, 7), out)
    }

    @Test fun aSilentStemAddsNothingAndAShortInputCountsAsSilenceAfterItsEnd() {
        val out = ShortArray(3)
        StemMix.sum(listOf(shortArrayOf(100, 200, 300), shortArrayOf(50)), floatArrayOf(0f, 1f), out, 3)
        assertContentEquals(shortArrayOf(50, 0, 0), out)
    }

    @Test fun thePathsFollowTheSongFolder() {
        assertEquals("Song 1a2b3c4d/stems/vocals.m4a", Stem.path("Song 1a2b3c4d", Stem.Vocals))
        assertEquals("Song 1a2b3c4d/stems/instrumental.m4a", Stem.instrumentalPath("Song 1a2b3c4d"))
        assertEquals("Drums", Stem.Drums.title)
        assertEquals(listOf("drums", "bass", "other", "vocals"), Stem.entries.map { it.id })
    }
}
