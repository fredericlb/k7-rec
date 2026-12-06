// Json.kt: a small JSON codec (parse to Map/List/String/Long/Double/Boolean/null, write with sorted keys).
// Own code so the store tests on the JVM with no library; the iOS records are what it reads (docs/android.md).
package rocks.k7.rec.store

class JsonException(message: String) : Exception(message)

object Json {
    fun parse(text: String): Any? {
        val p = Parser(text)
        p.skip()
        val value = p.value()
        p.skip()
        if (p.i != text.length) throw JsonException("trailing text at ${p.i}")
        return value
    }

    /** The value as JSON, object keys sorted, so the same value is always the same text. */
    fun write(value: Any?): String = StringBuilder().also { put(it, value) }.toString()

    private fun put(out: StringBuilder, v: Any?) {
        when (v) {
            null -> out.append("null")
            is Boolean -> out.append(v)
            is Int, is Long -> out.append(v)
            is Float -> putNumber(out, v.toDouble())
            is Double -> putNumber(out, v)
            is String -> putString(out, v)
            is Map<*, *> -> {
                out.append('{')
                v.entries.sortedBy { it.key as String }.forEachIndexed { n, e ->
                    if (n > 0) out.append(',')
                    putString(out, e.key as String)
                    out.append(':')
                    put(out, e.value)
                }
                out.append('}')
            }
            is List<*> -> {
                out.append('[')
                v.forEachIndexed { n, x -> if (n > 0) out.append(','); put(out, x) }
                out.append(']')
            }
            else -> throw JsonException("cannot write ${v::class}")
        }
    }

    private fun putNumber(out: StringBuilder, d: Double) {
        if (!d.isFinite()) throw JsonException("not a finite number")
        out.append(if (d == Math.rint(d) && Math.abs(d) < 1e15) d.toLong().toString() else d.toString())
    }

    private fun putString(out: StringBuilder, s: String) {
        out.append('"')
        for (c in s) when {
            c == '"' -> out.append("\\\"")
            c == '\\' -> out.append("\\\\")
            c == '\n' -> out.append("\\n")
            c == '\r' -> out.append("\\r")
            c == '\t' -> out.append("\\t")
            c < ' ' -> out.append("\\u%04x".format(c.code))
            else -> out.append(c)
        }
        out.append('"')
    }

    private class Parser(val s: String) {
        var i = 0

        fun skip() { while (i < s.length && s[i] in " \t\r\n") i++ }

        fun value(): Any? {
            if (i >= s.length) throw JsonException("unexpected end")
            return when (val c = s[i]) {
                '{' -> obj()
                '[' -> arr()
                '"' -> str()
                't' -> lit("true", true)
                'f' -> lit("false", false)
                'n' -> lit("null", null)
                else -> if (c == '-' || c in '0'..'9') num() else throw JsonException("unexpected '$c' at $i")
            }
        }

        fun lit(word: String, v: Any?): Any? {
            if (!s.startsWith(word, i)) throw JsonException("bad literal at $i")
            i += word.length
            return v
        }

        fun obj(): Map<String, Any?> {
            val out = LinkedHashMap<String, Any?>()
            i++
            skip()
            if (s.getOrNull(i) == '}') { i++; return out }
            while (true) {
                skip()
                if (s.getOrNull(i) != '"') throw JsonException("key expected at $i")
                val key = str()
                skip()
                if (s.getOrNull(i) != ':') throw JsonException("':' expected at $i")
                i++
                skip()
                out[key] = value()
                skip()
                when (s.getOrNull(i++)) {
                    ',' -> continue
                    '}' -> return out
                    else -> throw JsonException("',' or '}' expected at ${i - 1}")
                }
            }
        }

        fun arr(): List<Any?> {
            val out = mutableListOf<Any?>()
            i++
            skip()
            if (s.getOrNull(i) == ']') { i++; return out }
            while (true) {
                skip()
                out += value()
                skip()
                when (s.getOrNull(i++)) {
                    ',' -> continue
                    ']' -> return out
                    else -> throw JsonException("',' or ']' expected at ${i - 1}")
                }
            }
        }

        fun str(): String {
            val out = StringBuilder()
            i++
            while (true) {
                if (i >= s.length) throw JsonException("unterminated string")
                val c = s[i++]
                when (c) {
                    '"' -> return out.toString()
                    '\\' -> {
                        when (val e = s.getOrNull(i++)) {
                            '"', '\\', '/' -> out.append(e)
                            'n' -> out.append('\n')
                            'r' -> out.append('\r')
                            't' -> out.append('\t')
                            'b' -> out.append('\b')
                            'f' -> out.append('\u000c')
                            'u' -> {
                                val hex = s.substring(i, minOf(i + 4, s.length))
                                out.append(hex.toIntOrNull(16)?.toChar() ?: throw JsonException("bad \\u at $i"))
                                i += 4
                            }
                            else -> throw JsonException("bad escape at ${i - 1}")
                        }
                    }
                    else -> out.append(c)
                }
            }
        }

        fun num(): Any {
            val start = i
            if (s[i] == '-') i++
            while (i < s.length && (s[i] in '0'..'9' || s[i] in ".eE+-")) i++
            val text = s.substring(start, i)
            return text.toLongOrNull() ?: text.toDoubleOrNull() ?: throw JsonException("bad number '$text'")
        }
    }
}

/** A JSON object read as a row: a field that is missing, null or of another type reads as its zero. */
class Row(val map: Map<String, Any?>) {
    fun string(key: String): String = map[key] as? String ?: ""
    fun double(key: String): Double = (map[key] as? Number)?.toDouble() ?: 0.0
    fun int(key: String): Int = (map[key] as? Number)?.toInt() ?: 0
    fun bool(key: String): Boolean = map[key] as? Boolean ?: false
    fun strings(key: String): List<String> = (map[key] as? List<*>)?.filterIsInstance<String>() ?: emptyList()
    fun floats(key: String): List<Float> = (map[key] as? List<*>)?.filterIsInstance<Number>()?.map { it.toFloat() } ?: emptyList()
    fun row(key: String): Row? = (map[key] as? Map<*, *>)?.let(::of)
    fun rows(key: String): List<Row> = (map[key] as? List<*>)?.mapNotNull { (it as? Map<*, *>)?.let(::of) } ?: emptyList()

    companion object {
        private fun of(m: Map<*, *>) = Row(m.entries.associate { it.key as String to it.value })

        fun parse(text: String): Row {
            return of(Json.parse(text) as? Map<*, *> ?: throw JsonException("an object was expected"))
        }
    }
}
