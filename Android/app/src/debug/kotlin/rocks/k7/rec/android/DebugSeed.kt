// DebugSeed.kt (debug): a sample song written through the mirror, so the screens show something before sync exists.
package rocks.k7.rec.android

object DebugSeed {
    private val chords = """
        [Intro]
        Am   G   F   E

        [Verse]
        Am              G
        Oh sinnerman, where you gonna run to?
        F               E
        Where you gonna run to?
        [Am]All on that [G]day
    """.trimIndent()

    private val lyrics = """
        [Verse]
        {{00:12.50}} Oh sinnerman, where you gonna run to?
        {{00:18.00}} Where you gonna run to?
        {{00:24.25}} All on that day
    """.trimIndent()

    private val tab = """
        Riff (tuning: standard)
        e|--0--2--3--|--0--2--3--|  x2
        B|--1--1--0--|--1--1--0--|
        G|--0--2--0--|--0--2--0--|
        D|--2--2--0--|--2--2--0--|
        A|--3-----2--|--3-----2--|
        E|--------3--|--------3--|
    """.trimIndent()

    private val score = """<?xml version="1.0" encoding="UTF-8"?>
<score-partwise version="3.1"><part-list>
<score-part id="P1"><part-name>Piano</part-name></score-part>
<score-part id="P2"><part-name>Bass</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>1</divisions><key><fifths>0</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef></attributes>
<note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
<note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
<note><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note>
<note><pitch><step>F</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
<measure number="2"><note><pitch><step>G</step><octave>4</octave></pitch><duration>2</duration><type>half</type></note>
<note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><type>half</type></note></measure></part>
<part id="P2"><measure number="1"><attributes><divisions>1</divisions><key><fifths>0</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>F</sign><line>4</line></clef></attributes>
<note><pitch><step>C</step><octave>2</octave></pitch><duration>4</duration><type>whole</type></note></measure>
<measure number="2"><note><pitch><step>G</step><octave>2</octave></pitch><duration>4</duration><type>whole</type></note></measure></part>
</score-partwise>"""

    private fun sampleImage(): ByteArray {
        val bmp = android.graphics.Bitmap.createBitmap(600, 400, android.graphics.Bitmap.Config.ARGB_8888)
        val c = android.graphics.Canvas(bmp)
        c.drawColor(android.graphics.Color.WHITE)
        val p = android.graphics.Paint().apply { color = android.graphics.Color.BLACK; textSize = 48f; strokeWidth = 3f }
        c.drawText("Sample image sheet", 40f, 120f, p)
        for (i in 0..4) c.drawLine(40f, 200f + i * 20f, 560f, 200f + i * 20f, p)
        return java.io.ByteArrayOutputStream().also { bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }

    private fun samplePdf(): ByteArray {
        val doc = android.graphics.pdf.PdfDocument()
        for (n in 1..2) {
            val page = doc.startPage(android.graphics.pdf.PdfDocument.PageInfo.Builder(595, 842, n).create())
            page.canvas.drawText("Sample PDF sheet, page $n", 60f, 100f, android.graphics.Paint().apply { textSize = 28f })
            doc.finishPage(page)
        }
        return java.io.ByteArrayOutputStream().also { doc.writeTo(it); doc.close() }.toByteArray()
    }

    fun run(model: LibraryModel) {
        if (model.mirror.songs().isNotEmpty()) return
        model.files.write("Songs/sinnerman 1a2b3c4d/chords.txt", chords.toByteArray())
        model.files.write("Songs/sinnerman 1a2b3c4d/lyrics.txt", lyrics.toByteArray())
        model.files.write("Songs/sinnerman 1a2b3c4d/tabs.txt", tab.toByteArray())
        model.files.write("Songs/sinnerman 1a2b3c4d/sheets/line.musicxml", score.toByteArray())
        model.files.write("Songs/sinnerman 1a2b3c4d/sheets/picture.png", sampleImage())
        model.files.write("Songs/sinnerman 1a2b3c4d/sheets/pages.pdf", samplePdf())
        fun file(id: String, kind: String, name: String, position: Int, dir: String = "") =
            """{"id":"$id","songId":"s1","kind":"$kind","path":"sinnerman 1a2b3c4d/$dir$name","name":"$name","position":$position}"""
        val record = """{"song":{"id":"s1","title":"Sinnerman","artist":"Nina Simone","favorite":true,"capo":2,"folder":"sinnerman 1a2b3c4d"},""" +
            """"files":[${file("f1", "chords", "chords.txt", 0)},${file("f2", "lyrics", "lyrics.txt", 1)},${file("f3", "tabs", "tabs.txt", 2)},${file("f7", "audio", "original.m4a", 6)},""" +
            """${file("f4", "sheet", "line.musicxml", 3, "sheets/")},${file("f5", "sheet", "picture.png", 4, "sheets/")},${file("f6", "sheet", "pages.pdf", 5, "sheets/")}]}"""
        model.mirror.apply("song-s1.json", record.toByteArray())
        model.reload()
    }
}
