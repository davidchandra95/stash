package local.stash.model

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.Month
import local.stash.document.Span

/**
 * Finds dates, times, tags and priorities in the text of a task.
 * A port of `src/projects/smartInput.ts`, checked against it by `fixtures/tasks/input.json`.
 */
object SmartInput {
    data class Match<T>(val span: Span, val text: String, val value: T)
    data class Time(val start: LocalTime, val end: LocalTime?)

    private val weekdays = DayOfWeek.entries.map { it.name.lowercase() }
    private val months = Month.entries.map { it.name.lowercase() }
    private fun names(list: List<String>) = list.joinToString("|") { "$it|${it.take(3)}" }

    /** Compiles a JavaScript pattern. Java and Android each have their own idea of `\b`, `\d` and `\s`. */
    private fun regex(pattern: String): Regex {
        val word = "[A-Za-z0-9_]"
        return Regex(
            pattern.replace("\\b", "(?:(?<=$word)(?!$word)|(?<!$word)(?=$word))").replace("\\d", "[0-9]")
                .replace("\\s", "[ \t\n\u000B\u000C\r\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]"),
            RegexOption.IGNORE_CASE,
        )
    }

    private val repeatSchedule = regex(
        """\b(?:every|each)\s+(?:(?:other|single|\d+)\s+)?(?:${names(weekdays)}|days?|weeks?|months?|years?|weekdays?|weekends?)(?:s)?\b""",
    )
    /** "by" belongs to the deadline, except in "stop by tomorrow", where it belongs to the verb. */
    private const val BY = """(?:due\s+)?(?<!\b(?:stop|drop|swing|come|pass|go)\s{1,50})by"""
    private const val ORDINAL = """\d{1,2}(?:st|nd|rd|th)?"""
    private val namedDate =
        """(?:(?:${names(months)})\.? $ORDINAL|$ORDINAL (?:${names(months)})\.?)(?:,? \d{4})?"""
    private val dateExpression = regex(
        """(?<![\p{L}\p{N}_/@.-])(?:on |$BY |due )?(?:""" +
            """\d{4}-\d{2}-\d{2}|$namedDate|""" +
            """(?:in \d{1,3} (?:days?|weeks?|months?|years?))|""" +
            """(?:\d{1,3} (?:days?|weeks?|months?|years?) later)|""" +
            """(?:next (?:week|month|year))|""" +
            """(?:(?:next |this )?(?:${names(weekdays)}))|today|tomorrow|tod|td|tmr)""" +
            """(?![\p{L}\p{N}_/@-]|\.[\p{L}\p{N}])""",
    )
    private const val TIME = """(?:\d{1,2}(?::\d{2})?\s*(?:am|pm)|\d{1,2}:\d{2})"""
    private val timeExpression = regex(
        """(?<![\p{L}\p{N}_/@.:-])(?:@|at\s+|$BY\s+)?$TIME(?![\p{L}\p{N}_/@:-]|\.[\p{L}\p{N}])""",
    )
    private val timeRange = regex(
        """(?<![\p{L}\p{N}_/@.:-])(?:@|at\s+|from\s+)?($TIME)\s*(?:to|until|[-–])\s*($TIME)(?![\p{L}\p{N}_/@:-])""",
    )

    private val protects = regex("""\b(?:not|remind(?:\s+me)?)\s+$""")
    private val joins = regex("""^\s*(?:to|through|thru|until|[-–])\s*$""")
    private val and = regex("""^\s*and\s*$""")
    private val between = regex("""\bbetween\s*$""")
    private val badBefore = regex("""\b(?:every(?:\s+other)?|each|not|until|from|remind(?:\s+me)?)\s+$""")
    private val badJoinBefore = regex("""(?:\b(?:to|through|thru|until)|[-–])\s*$""")
    private val badAfter = regex("""^\s*(?:(?:to|through|thru|until)\b|[-–])""")
    private val clock = regex("""^(?:@|at\s+|(?:due\s+)?by\s+)?(\d{1,2})(?::(\d{2}))?\s*(am|pm)?$""")
    private val datePrefix = regex("""^(?:on|(?:due\s+)?by|due) """)
    private val isoDate = regex("""^(\d{4})-(\d{2})-(\d{2})$""")
    private val relative = regex("""^(?:in )?(\d+) (days?|weeks?|months?|years?)(?: later)?$""")
    private val nextUnit = regex("""^next (week|month|year)$""")
    private val weekdayName = regex("""^(?:(next|this) )?([a-z]+)$""")
    private val named =
        regex("""^(?:([a-z]+)\.? (\d+)(?:st|nd|rd|th)?|(\d+)(?:st|nd|rd|th)? ([a-z]+)\.?)(?:,? (\d{4}))?$""")
    private val priority = regex("""(^|\s)((?:!!|p)([1-4]))(?=\s|$|[.,;!?])""")
    private val spaceBeforePunctuation = regex("""\s+([,.;!?])""")

    private val MatchResult.span get() = Span(range.first, range.last + 1)
    private fun Regex.spans(text: String) = findAll(text).map { it.span }.toList()
    /** The groups of the first match. Groups that took no part are null. */
    private fun Regex.groups(text: String) = find(text)?.groups?.map { it?.value }

    // Context

    private fun isBlocked(text: String): Boolean {
        if (repeatSchedule in text) return true
        val found = (dateExpression.spans(text) + timeExpression.spans(text)).sortedBy { it.from }
        // A protected date also protects its following time, rather than defaulting that time to today.
        if (found.any { protects in text.take(it.from) }) return true
        return found.zipWithNext().any { (previous, next) ->
            val gap = if (previous.to < next.from) text.substring(previous.to, next.from) else ""
            (joins in gap && timeRange.spans(text).none { previous.from >= it.from && next.from < it.to }) ||
                (and in gap && between in text.take(previous.from))
        }
    }
    private operator fun Regex.contains(text: String) = containsMatchIn(text)
    private fun isUnsupported(text: String, span: Span): Boolean {
        val before = text.take(span.from)
        return badBefore in before || badJoinBefore in before || badAfter in text.drop(span.to)
    }

    // Times

    private fun time(text: String): LocalTime? {
        val parts = clock.groups(text.trim()) ?: return null
        var hour = parts[1]!!.toInt()
        val minute = parts[2]?.toInt() ?: 0
        parts[3]?.let { half ->
            if (hour !in 1..12) return null
            hour = hour % 12 + if (half.equals("pm", ignoreCase = true)) 12 else 0
        }
        return if (hour < 24 && minute < 60) LocalTime.of(hour, minute) else null
    }
    fun times(text: String): List<Match<Time>> {
        if (isBlocked(text)) return emptyList()
        val matches = ArrayList<Match<Time>>()
        val ranges = timeRange.findAll(text).toList()
        for (range in ranges) {
            if (isUnsupported(text, range.span)) continue
            val start = time(range.groupValues[1]) ?: continue
            val end = time(range.groupValues[2]) ?: continue
            if (start != end) matches += Match(range.span, range.value, Time(start, end))
        }
        for (single in timeExpression.findAll(text)) {
            if (ranges.any { single.range.first in it.range } || isUnsupported(text, single.span)) continue
            time(single.value)?.let { matches += Match(single.span, single.value, Time(it, null)) }
        }
        return matches.sortedBy { it.span.from }
    }

    // Dates

    private fun shift(day: LocalDate, amount: Long, unit: String): LocalDate? = when (unit.first()) {
        'd' -> day.plusDays(amount)
        'w' -> day.plusWeeks(amount)
        'm' -> day.plusMonths(amount)
        else -> day.plusYears(amount)
    }.takeIf { it.year <= LAST_YEAR }

    private fun resolve(text: String, today: LocalDate): LocalDate? {
        val phrase = text.lowercase().replace(datePrefix, "")
        isoDate.groups(phrase)?.let { return dayOf(it[1]!!.toInt(), it[2]!!.toInt(), it[3]!!.toInt()) }
        when (phrase) {
            "today", "tod", "td" -> return today
            "tomorrow", "tmr" -> return shift(today, 1, "day")
        }
        relative.groups(phrase)?.let { return shift(today, it[1]!!.toLong(), it[2]!!) }
        nextUnit.groups(phrase)?.let { return shift(today, 1, it[1]!!) }
        weekdayName.groups(phrase)?.let { parts ->
            val index = weekdays.indexOfFirst { it.startsWith(parts[2]!!) }
            if (index < 0) return@let
            val distance = Math.floorMod(index - today.dayOfWeek.ordinal, 7)
            return shift(today, if (distance == 0 && parts[1] == "next") 7 else distance.toLong(), "day")
        }
        val parts = named.groups(phrase) ?: return null
        val month = months.indexOfFirst { it.startsWith(parts[1] ?: parts[4]!!) } + 1
        val day = (parts[2] ?: parts[3]!!).toInt()
        parts[5]?.let { return dayOf(it.toInt(), month, day) }
        // Missing years use the next valid occurrence, including leap day.
        return (today.year until today.year + 8).firstNotNullOfOrNull { year -> dayOf(year, month, day)?.takeIf { it >= today } }
    }
    fun dates(text: String, today: LocalDate): List<Match<LocalDate>> {
        if (isBlocked(text)) return emptyList()
        return dateExpression.findAll(text).toList().mapNotNull { match ->
            if (isUnsupported(text, match.span)) null else resolve(match.value, today)?.let { Match(match.span, match.value, it) }
        }
    }

    // Tags and priorities

    private const val CLOSING = ".,!?;:)]}>\"'”’"
    private const val MAX_TAG = 50
    private fun tagName(name: String): String {
        val lower = name.lowercase()
        // Whole characters, so that an emoji is never cut in half.
        return if (lower.codePointCount(0, lower.length) <= MAX_TAG) lower else lower.take(lower.offsetByCodePoints(0, MAX_TAG))
    }
    /** `#tag` words. A bare number stays text, so "Fix bug #123" is not tagged. */
    fun tags(text: String): List<Match<String>> {
        val matches = ArrayList<Match<String>>()
        var index = 0
        while (index < text.length) {
            if (text[index] != '#' || (index > 0 && !text[index - 1].isWhitespace())) {
                index++
                continue
            }
            val next = (index until text.length).firstOrNull { text[it].isWhitespace() } ?: text.length
            val word = text.substring(index, next).trimEnd { it in CLOSING }
            val name = word.drop(1)
            if (name.isNotEmpty() && !name.startsWith("#") && !name.all { it in '0'..'9' }) {
                matches += Match(Span(index, index + word.length), word, tagName(name))
            }
            index = next
        }
        return matches
    }
    /** Standalone `p1` or `!!1` (high) to `p4` or `!!4` (none). */
    fun priorities(text: String): List<Match<Priority>> = priority.findAll(text).map { match ->
        val word = match.groupValues[2]
        val end = match.range.last + 1
        Match(Span(end - word.length, end), word, Priority.entries[4 - match.groupValues[3].toInt()])
    }.toList()

    /** The text without the words that were understood. Nothing but those words still makes a title. */
    fun title(text: String, without: List<Span>): String {
        val rest = without.sortedByDescending { it.from }.fold(text) { title, span ->
            listOf(title.take(span.from).trimEnd(), title.drop(span.to).trimStart()).filter { it.isNotEmpty() }.joinToString(" ")
        }
        return rest.replace(spaceBeforePunctuation, "$1").trim().ifEmpty { text.trim() }
    }
}
