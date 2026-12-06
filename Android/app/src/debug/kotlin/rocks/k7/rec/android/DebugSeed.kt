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

    fun run(model: LibraryModel) {
        if (model.mirror.songs().isNotEmpty()) return
        model.files.write("Songs/sinnerman/chords.txt", chords.toByteArray())
        model.files.write("Songs/sinnerman/lyrics.txt", lyrics.toByteArray())
        model.files.write("Songs/sinnerman/tabs.txt", tab.toByteArray())
        fun file(id: String, kind: String, name: String, position: Int) =
            """{"id":"$id","songId":"s1","kind":"$kind","path":"Songs/sinnerman/$name","name":"$name","position":$position}"""
        val record = """{"song":{"id":"s1","title":"Sinnerman","artist":"Nina Simone","favorite":true,"capo":2,"folder":"Songs/sinnerman"},""" +
            """"files":[${file("f1", "chords", "chords.txt", 0)},${file("f2", "lyrics", "lyrics.txt", 1)},${file("f3", "tabs", "tabs.txt", 2)}]}"""
        model.mirror.apply("song-s1.json", record.toByteArray())
        model.reload()
    }
}
