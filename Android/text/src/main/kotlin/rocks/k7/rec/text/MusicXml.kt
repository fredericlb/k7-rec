// MusicXml.kt: what the score viewer reads off a sheet file: its kind, a MusicXML file as text (an .mxl unzipped),
// its parts, and the same file with one part kept. Pure, so it is tested without a view (docs/score.md).
package rocks.k7.rec.text

import java.io.ByteArrayInputStream
import java.io.IOException
import java.util.zip.ZipException
import java.util.zip.ZipInputStream

/** How a sheet is drawn, told by its file's extension: a PDF, an image, or the score view. */
enum class SheetKind {
    Pdf, Image, Score;

    companion object {
        private val scoreExtensions = setOf("musicxml", "mxl", "xml")

        fun of(name: String): SheetKind {
            val ext = name.substringAfterLast('.', "").lowercase()
            return if (ext == "pdf") Pdf else if (ext in scoreExtensions) Score else Image
        }
    }
}

object MusicXml {
    data class Part(val id: String, val name: String)

    class Failure(message: String) : IOException(message)

    private val scorePart = rx("""<score-part\b[^>]*\bid\s*=\s*["']([^"']+)["'][^>]*>([\s\S]*?)</score-part>""")
    private val partGroup = rx("""<part-group\b[^>]*/>|<part-group\b[^>]*>[\s\S]*?</part-group>""")
    private val partBody = rx("""<part\b[^>]*\bid\s*=\s*["']([^"']+)["'][^>]*>[\s\S]*?</part>""")
    private val partName = rx("""<part-name\b[^>]*>([\s\S]*?)</part-name>""")
    private val rootFile = rx("""<rootfile\b[^>]*\bfull-path\s*=\s*["']([^"']+)["']""")

    fun isZip(data: ByteArray): Boolean =
        data.size > 4 && data[0] == 0x50.toByte() && data[1] == 0x4B.toByte() && data[2] == 3.toByte() && data[3] == 4.toByte()

    /** A score file's bytes as MusicXML text, compressed or not. */
    fun text(data: ByteArray): String {
        if (isZip(data)) return unzipScore(data)
        return decode(data) ?: throw Failure("This score is not UTF-8 text.")
    }

    private fun decode(data: ByteArray): String? {
        if (data.size >= 2 && data[0] == 0xFF.toByte() && data[1] == 0xFE.toByte()) return String(data, Charsets.UTF_16LE).removePrefix("﻿")
        if (data.size >= 2 && data[0] == 0xFE.toByte() && data[1] == 0xFF.toByte()) return String(data, Charsets.UTF_16BE).removePrefix("﻿")
        val decoder = Charsets.UTF_8.newDecoder()
        return try { decoder.decode(java.nio.ByteBuffer.wrap(data)).toString().removePrefix("﻿") } catch (e: java.nio.charset.CharacterCodingException) { null }
    }

    /** Each part's id and name, in score order; a part with no name is "Part n". */
    fun parts(xml: String): List<Part> = scorePart.findAll(xml).mapIndexed { i, m ->
        val raw = partName.find(m.groupValues[2])?.groupValues?.get(1) ?: ""
        val name = decodeEntities(raw).trim()
        Part(m.groupValues[1], name.ifEmpty { "Part ${i + 1}" })
    }.toList()

    /** The file with one part alone, by index into `parts`; an index out of range returns it whole. */
    fun keepPart(xml: String, index: Int): String {
        val parts = parts(xml)
        if (parts.size <= 1 || index !in parts.indices) return xml
        val kept = parts[index].id
        var out = scorePart.replace(xml) { if (it.groupValues[1] == kept) it.value else "" }
        // A group bracket names parts that are gone; one part needs no bracket.
        out = partGroup.replace(out, "")
        return partBody.replace(out) { if (it.groupValues[1] == kept) it.value else "" }
    }

    private fun decodeEntities(s: String) =
        s.replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&apos;", "'").replace("&amp;", "&")

    /** The score an .mxl names in META-INF/container.xml, else its one .musicxml or .xml outside META-INF. */
    private fun unzipScore(data: ByteArray): String {
        val entries = LinkedHashMap<String, ByteArray>()
        try {
            ZipInputStream(ByteArrayInputStream(data)).use { zip ->
                while (true) {
                    val e = zip.nextEntry ?: break
                    if (e.isDirectory) continue
                    val ext = e.name.substringAfterLast('.', "").lowercase()
                    if (e.name == "META-INF/container.xml" || (!e.name.startsWith("META-INF/") && ext in setOf("musicxml", "xml"))) {
                        entries[e.name] = zip.readBytes()
                    }
                }
            }
        } catch (e: ZipException) {
            throw Failure("This .mxl is not a readable archive.")
        }
        val named = entries["META-INF/container.xml"]?.let { rootFile.find(String(it))?.groupValues?.get(1) }
        val name = named ?: entries.keys.filter { !it.startsWith("META-INF/") }.minOrNull() ?: throw Failure("This .mxl holds no score.")
        val bytes = entries[name] ?: throw Failure("This .mxl holds no score.")
        return decode(bytes) ?: throw Failure("This score is not UTF-8 text.")
    }
}
