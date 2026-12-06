// The song folder's names, per packages/mediatek/docs/songbook.md; ported from SongFolderLayoutTests.swift.
package rocks.k7.rec.text

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class SongFolderLayoutTest {
    @Test fun namesMatchTheSongbook() {
        assertEquals(listOf("lyrics.txt", "tabs.txt", "chords.txt"), SongFolderLayout.textFiles)
        assertEquals("song.yaml", SongFolderLayout.SIDECAR)
        assertEquals("sheets/score.pdf", SongFolderLayout.sheetPath("score.pdf"))
    }

    @Test fun masterIsOriginalWithAnyExtension() {
        assertTrue(SongFolderLayout.isMaster("original.flac"))
        assertTrue(SongFolderLayout.isMaster("original.m4a"))
        assertFalse(SongFolderLayout.isMaster("original."))
        assertFalse(SongFolderLayout.isMaster("lyrics.txt"))
    }

    @Test fun aSongIsInTheSongbookWhenItCarriesATextOrASheet() {
        assertTrue(SongFolderLayout.carriesSongbook(listOf("original.flac", "tabs.txt")))
        assertTrue(SongFolderLayout.carriesSongbook(listOf("sheets/score.pdf")))
        assertFalse(SongFolderLayout.carriesSongbook(listOf("original.flac", "song.yaml")))
    }
}
