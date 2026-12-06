// Rx.kt: regex helpers over UTF-16 offsets, as the TS regexes (and the Swift port) index.
// Patterns are ASCII-explicit ([0-9], \z) so JS, ICU and java.util.regex agree (docs/android.md).
package rocks.k7.rec.text

import java.util.regex.Pattern

// Android's ICU engine is Unicode-aware already and rejects the flag and the inline `(?U)`; the JVM needs the flag.
internal fun rx(pattern: String, ignoreCase: Boolean = false, multiline: Boolean = false): Regex {
    var flags = 0
    if (ignoreCase) flags = flags or Pattern.CASE_INSENSITIVE
    if (multiline) flags = flags or Pattern.MULTILINE
    val pattern = try {
        Pattern.compile(pattern, flags or Pattern.UNICODE_CHARACTER_CLASS)
    } catch (e: IllegalArgumentException) {
        Pattern.compile(pattern, flags)
    }
    return pattern.toRegex()
}

internal val newline = rx("\\r?\\n")
internal val whitespaceRun = rx("\\s+")

internal fun Regex.test(s: String): Boolean = containsMatchIn(s)

/** The text of group `n`, or null when it did not take part. */
internal fun MatchResult.group(n: Int): String? = groups[n]?.value

internal val MatchResult.start: Int get() = range.first
internal val MatchResult.end: Int get() = range.last + 1

/** JS `trim()`. */
internal val String.jsTrimmed: String get() = trim()

/** JS `split(/\r?\n/)`: a trailing empty piece is kept. */
internal val String.jsLines: List<String> get() = newline.split(this)

/** JS `split(/\s+/)` on a trimmed string: an empty string gives one empty token. */
internal fun splitWhitespace(s: String): List<String> = whitespaceRun.split(s.jsTrimmed)

internal fun leadingWhitespace(s: String): String = s.takeWhile { it.isWhitespace() }
