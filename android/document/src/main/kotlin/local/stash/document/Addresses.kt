package local.stash.document

import kotlinx.serialization.json.JsonPrimitive

/**
 * Finds web and mail addresses in typed text.
 *
 * Accepts the same words as the current app, which uses linkifyjs and the rules in `src/editor/links.ts`.
 */
object Address {
    class Found(val from: Int, val to: Int, val href: String)

    /** The address in a word, without brackets or punctuation around it. */
    fun find(word: String): Found? {
        href(word)?.let { return Found(0, word.length, it) }
        if (word.length > 2 && "${word.first()}${word.last()}" in setOf("()", "[]")) {
            val href = href(word.substring(1, word.length - 1))
            // In `(example.com/a(b)` the last bracket belongs to the address, which leaves the first one alone.
            if (href != null && href(word.substring(1)) == null) return Found(1, word.length - 1, href)
        }
        return punctuated(word)
    }

    /** A full address followed by the end of a sentence. */
    private fun punctuated(word: String): Found? {
        fun trimmed(from: Int, to: Int): Int {
            var end = to
            while (end > from && word[end - 1] in ".,;:!?") end--
            return end
        }
        var start = 0
        var end = trimmed(0, word.length)
        if (end == word.length || end == 0) return null
        if (end > 1 && "${word[0]}${word[end - 1]}" in setOf("()", "[]", "\"\"", "''")) {
            start = 1
            end = trimmed(1, end - 1)
        }
        val address = word.substring(start, end)
        val host = web.matchEntire(address)?.groupValues?.get(1) ?: return null
        return if ('.' in host || host.lowercase() == "localhost") Found(start, end, address) else null
    }

    /** Where a word leads when all of it is an address. */
    fun href(word: String): String? {
        if ('.' !in word && ':' !in word) return null
        val scheme = scheme.find(word)
        val result = if (scheme != null) {
            val rest = word.substring(scheme.range.last + 1)
            if (rest.isEmpty()) return null
            val first = rest.codePointAt(0)
            val starts = if (scheme.groups[1] == null) first !in ending else {
                first == '/'.code || first == '?'.code || Character.isLetterOrDigit(first)
            }
            if (!starts || !endsWell(if (first == '?'.code) rest.drop(1) else rest) && rest != "?") return null
            word
        } else {
            val site = site.matchEntire(word)
            val local = if (site == null) local.matchEntire(word) else null
            val mail = if (site == null && local == null) mail.matchEntire(word) ?: return null else null
            if (site != null && site.groupValues[1].lowercase() !in domains || mail != null && mail.groupValues[1].lowercase() !in domains) return null
            val path = site?.groupValues?.get(2) ?: local?.groupValues?.get(1).orEmpty()
            if (path.length > 1 && !endsWell(path.drop(1))) return null
            if (mail != null) "mailto:$word" else "http://$word"
        }
        return result.takeIf { isLinked(word) }
    }

    // Written with escapes for every sign, because Android and Java read some of them differently.
    private const val LETTER = "\\p{L}0-9"
    private const val HOST = "(?:[$LETTER]+(?:-+[$LETTER]+)*\\.)+"
    private const val PLAIN = "[^\\s<>\"\\{\\}\\|\\\\\\^`\\[\\]"
    private val scheme = Regex("^(?:(?:https?|ftps?)://|(mailto|file):)", RegexOption.IGNORE_CASE)
    private val web = Regex("https?://(?:$PLAIN/?#]*@)?($PLAIN/?#:]+)$PLAIN]*", RegexOption.IGNORE_CASE)
    private val site = Regex("$HOST([$LETTER\\-]+)(?::[0-9]+)?(/.*)?")
    private val local = Regex("localhost(?::[0-9]+)?(/.*)?", RegexOption.IGNORE_CASE)
    private val mail = Regex("[$LETTER~](?:\\.?[$LETTER\\&'\\*\\\\`\\^\\$=\\{\\}%\\|\\+#\\?/~_\\-])*@$HOST([$LETTER\\-]+)")
    private val allowed = Regex(
        "^(?:(?:https?|ftps?|mailto|tel|callto|sms|cid|xmpp|file|upnote2):|[^a-z]|[a-z0-9+.\\-]+(?:[^a-z+.\\-:]|$))", RegexOption.IGNORE_CASE,
    )
    private val anyScheme = Regex("^[a-z][a-z0-9+.\\-]*:(//)?", RegexOption.IGNORE_CASE)
    private val number = Regex("[0-9]{1,3}(?:\\.[0-9]{1,3}){3}")

    /** What an address can have inside, but not at its end. */
    private val ending = "':,.!%?\";<>{}[]()（）「」『』＜＞".map { it.code }.toSet()
    private val pairs = listOf("{}", "[]", "()", "<>", "（）", "「」", "『』", "＜＞").associate { it[0].code to it[1].code }

    /** A bracket can end an address when it was opened inside of it. */
    private fun endsWell(text: String): Boolean {
        var open: Int? = null
        var isComplete = false
        for (character in text.codePoints()) {
            if (character == '・'.code) return false
            val close = pairs[character]
            if (open != null && character == open) {
                open = null
                isComplete = true
            } else if (open == null && close != null) {
                open = close
                isComplete = false
            } else {
                isComplete = character !in ending
            }
        }
        return isComplete
    }
    /** Some words are addresses but stay text, such as `localhost` and `192.168.0.1`. */
    private fun isLinked(word: String): Boolean {
        if (allowed.find(word) == null) return false
        val scheme = anyScheme.find(word)
        if (scheme != null && (scheme.groups[1] != null || '@' !in word)) return true
        val host = word.split('@').last { it.isNotEmpty() }.takeWhile { it !in "/?#:" }
        return '.' in host && !number.matches(host)
    }

    /** Endings such as `com`, generated by `fixtures/editor/links.fixtures.ts`. */
    private val domains: Set<String> by lazy {
        val file = Address::class.java.getResourceAsStream("/stash/domains.txt") ?: error("The list of web domains is missing")
        file.bufferedReader().useLines { lines -> lines.filter { it.isNotEmpty() }.toHashSet() }
    }
}

/** What the steps changed, as places in the note after all of them. */
private val Transaction.changedRanges: List<IntRange> get() {
    val changes = LinkedHashSet<Pair<Int, Int>>()
    for ((index, step) in steps.withIndex()) {
        val places = when (step) {
            is Step.AddMark -> listOf(step.from to step.to)
            is Step.RemoveMark -> listOf(step.from to step.to)
            else -> step.map.ranges.map { it.start to it.start + it.oldSize }
        }
        val rest = mapping(index)
        for ((from, to) in places) {
            val start = rest.map(from, -1)
            changes += start to maxOf(start, rest.map(to))
        }
    }
    return changes.filter { change -> changes.none { it != change && it.first <= change.first && it.second >= change.second } }
        .map { it.first..it.second }
}

/** Any space or line break, as JavaScript sees them. */
private fun isSpace(char: Char) = when (char.code) {
    in 9..13, 0x20, 0xA0, 0x1680, in 0x2000..0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF -> true
    else -> false
}
private fun endsWord(char: Char) = char.code <= 0x20 || char.code == 0x180E || char.code in 0x2000..0x2029 || isSpace(char)

/** The text of a block, with one character for each item in it, so that places in it match the note. */
internal fun Node.line(): String = buildString {
    for (child in content.children) child.text?.let(::append) ?: repeat(child.nodeSize) { append(' ') }
}

/** Check existing inline tags and link addresses at a word boundary in the changed blocks. */
internal fun Transaction.checkWords(after: Transaction) {
    for (change in after.changedRanges) {
        val blocks = ArrayList<Pair<Node, Int>>()
        original.doc.nodesBetween(change.first, change.last) { node, pos, _, _ ->
            if (node.isTextblock) blocks += node to pos + 1
            true
        }
        for ((node, pos) in blocks) {
            if (node.content.children.any { child -> child.marks.any { it.type.name == "bodyTag" } }) clearBrokenTags(node, pos)
        }
        val (block, start) = blocks.firstOrNull() ?: continue
        if (block.type.code) continue
        var line = block.line()
        if (blocks.size == 1) {
            // Inside a block, only a space ends a word.
            line = line.take(maxOf(0, change.last - start))
            if (line.length <= maxOf(0, change.first - start) || !endsWord(line.last())) continue
        }
        line = line.trimEnd(::endsWord)
        val from = line.indexOfLast(::endsWord) + 1
        link(line.substring(from), start + from)
    }
}
private fun Transaction.link(word: String, start: Int) {
    val found = Address.find(word) ?: return
    val from = start + found.from
    val to = start + found.to
    var isFree = true
    doc.nodesBetween(from, to) { node, _, _, _ ->
        if (node.marks.any { it.type.name == "code" || it.type.name == "link" }) isFree = false
        isFree
    }
    if (isFree) addMark(from, to, linkMark(found.href))
}
private fun Transaction.linkMark(href: String) = schema.mark("link").create(mapOf("href" to JsonPrimitive(href)))

/** Makes the selected words a link when an address is pasted over them. */
fun Transaction.linkSelection(text: String): Boolean {
    if (selection.kind != Selection.Kind.TEXT || selection.isEmpty || !selection.start.sameParent(selection.end) || selection.start.parent.type.code) return false
    val href = Address.href(text.trim()) ?: return false
    addMark(selection.from, selection.to, linkMark(href))
    return docChanged
}
/** Inserts text from another app and links the full addresses in it. Words such as `notes.md` stay text. */
fun Transaction.insertLinkedText(text: String): Boolean {
    val start = selection.from
    if (!insertPlainText(text)) return false
    val end = selection.head
    val words = ArrayList<Pair<String, Int>>()
    doc.nodesBetween(start, end) { node, pos, _, _ ->
        if (!node.isTextblock || node.type.code) return@nodesBetween true
        val line = node.line()
        var at = maxOf(0, start - pos - 1)
        val last = minOf(line.length, end - pos - 1)
        while (at < last) {
            val to = (at until last).firstOrNull { endsWord(line[it]) } ?: last
            if (to > at) words += line.substring(at, to) to pos + 1 + at
            at = to + 1
        }
        false
    }
    for ((word, at) in words) if (full.containsMatchIn(word)) link(word, at)
    return true
}
private val full = Regex("https?://|\\bwww\\.|@", RegexOption.IGNORE_CASE)

/** Words that can be made a link, or already are one. */
class LinkTarget(val from: Int, val to: Int, val text: String, val href: String?, /** Without pictures or links to notes in it. */ val isText: Boolean)

/** The link around the caret, or what is selected. Null where nothing can be linked. */
val EditorState.linkTarget: LinkTarget? get() {
    if (selection.kind != Selection.Kind.TEXT || !selection.start.sameParent(selection.end)) return null
    val parent = selection.start.parent
    if (!parent.isTextblock || parent.type.code) return null
    val start = selection.start.start()
    val link = linkAround(parent, selection.from - start, selection.to - start)
    val from = start + (link?.from ?: (selection.from - start))
    val to = start + (link?.to ?: (selection.to - start))
    var isText = true
    doc.nodesBetween(from, to) { node, _, _, _ -> true.also { if (node.isInline && !node.isText) isText = false } }
    return LinkTarget(from, to, parent.line().substring(from - start, to - start), link?.href, isText)
}
/** Where a link leads that is at a place in the text of the note. */
fun Node.linkAt(pos: Int): String? {
    val place = resolve(pos)
    return if (place.parent.isTextblock) linkAround(place.parent, pos - place.start(), pos - place.start())?.href else null
}
/** One link can be several pieces of text, for example when a part of it is bold. */
private fun linkAround(parent: Node, from: Int, to: Int): Address.Found? {
    val links = ArrayList<Address.Found>()
    var at = 0
    for (child in parent.content.children) {
        val href = child.marks.firstOrNull { it.type.name == "link" }?.attrs?.get("href").string
        val end = at + child.nodeSize
        if (href != null) {
            val last = links.lastOrNull()
            if (last?.to == at && last.href == href) links[links.size - 1] = Address.Found(last.from, end, href) else links += Address.Found(at, end, href)
        }
        at = end
    }
    // Between two links the caret belongs to the one behind it, as in the current app.
    return links.lastOrNull { it.from <= from && to <= it.to }
}
/** Links words, and changes what they say. */
fun Transaction.setLink(target: LinkTarget, text: String, href: String): Boolean {
    val marks = (doc.resolve(target.from).nodeAfter?.takeIf { target.to > target.from }?.marks ?: storedMarks ?: doc.resolve(target.from).marks())
        .filter { it.type.name != "link" }
    val label = text.ifBlank { href }
    if (target.isText && (label != target.text || target.from == target.to)) {
        replaceWith(target.from, target.to, Fragment(schema.text(label, linkMark(href).addToSet(marks))))
        selection = Selection.text(doc, target.from + label.length)
        // What is typed next is not a part of the link.
        storedMarks = marks
    } else {
        addMark(target.from, target.to, linkMark(href))
    }
    return true
}
fun Transaction.removeLink(target: LinkTarget): Boolean {
    removeMark(target.from, target.to, schema.mark("link"))
    return true
}
/** What was typed as an address, completed. Null when it can't be opened. */
fun linkAddress(typed: String): String? {
    val text = typed.trim()
    if (text.startsWith(TASK_LINK)) return text.takeIf { taskInLink(it) != null }
    if (text.startsWith(NOTE_LINK)) return text.takeIf { noteInLink(it) != null }
    val href = Address.href(text)?.let { if (it != text && it.startsWith("http://")) "https://$text" else it } ?: text
    return href.takeIf { Regex("^(https?://|mailto:)\\S+$", RegexOption.IGNORE_CASE).matches(it) }
}

// Links to notes

private const val TASK_LINK = "stash://task/"
fun linkToTask(id: String) = TASK_LINK + id
fun taskInLink(link: String): String? = if (link.startsWith(TASK_LINK)) link.drop(TASK_LINK.length).takeIf(::isNoteId) else null

private const val NOTE_LINK = "upnote2://note/"
fun linkToNote(id: String) = NOTE_LINK + id
/** The note a link points to. */
fun noteInLink(link: String): String? =
    if (link.startsWith(NOTE_LINK)) link.drop(NOTE_LINK.length).substringBefore('#').takeIf(::isNoteId) else null
private fun isNoteId(id: String) = id.length in 1..128 && id.all { it in '0'..'9' || it in 'a'..'z' || it in 'A'..'Z' || it == '-' || it == '_' }

/** A part of a title typed after `[[`. */
data class LinkQuery(val from: Int, val to: Int, val text: String)
private val brackets = Regex("(\\\\*)(\\[\\[([^\\[\\]\\n]*)\\]{0,2})$")
val EditorState.linkQuery: LinkQuery? get() {
    val cursor = selection.cursor ?: return null
    if (!cursor.parent.isTextblock || cursor.parent.type.code) return null
    var text = ""
    var end = 0
    for (child in cursor.parent.content.children) {
        if (end >= cursor.parentOffset) break
        text = child.text?.let { text + it } ?: ""
        end += child.nodeSize
    }
    val line = text.dropLast(maxOf(0, end - cursor.parentOffset))
    // Most keys end here, so typing stays fast.
    if ("[[" !in line || cursor.marks().any { it.type.name == "code" }) return null
    val match = brackets.find(line) ?: return null
    if (match.groupValues[1].length % 2 != 0) return null
    // Only a typed [[query can own closing brackets after the caret. A pick or paste must leave them alone.
    val from = cursor.pos - match.groupValues[2].length
    val after = cursor.pos + 2
    val closes = after <= cursor.end() && doc.slice(cursor.pos, after).content.children.joinToString("") { it.textContent } == "]]"
    return LinkQuery(from, if (closes) after else cursor.pos, match.groupValues[3])
}
/** Puts a link to a note in place of a range in one text block. */
fun Transaction.insertNoteLink(id: String, title: String, from: Int, to: Int, separateWords: Boolean = false): Boolean {
    val place = doc.resolve(to)
    if (!isNoteId(id) || !place.parent.isTextblock || place.parent.type.code || from !in place.start()..to) return false
    val marks = place.parent.type.allowedMarks(storedMarks ?: place.marks())
    val node = schema.node("noteReference").create(mapOf("noteId" to JsonPrimitive(id), "fallbackTitle" to JsonPrimitive(title)), marks = marks)
    // The picker inserts a whole title. Keep it separate from adjoining words without changing paste or [[.
    val content = if (separateWords) Fragment(buildList {
        if (doc.resolve(from).nodeBefore?.text?.lastOrNull()?.isLetterOrDigit() == true) add(schema.text(" ", marks))
        add(node)
        if (place.nodeAfter?.text?.firstOrNull()?.isLetterOrDigit() == true) add(schema.text(" ", marks))
    }) else Fragment(node)
    replaceWith(from, to, content)
    selection = Selection.text(doc, from + content.size)
    return true
}

/** Insert a single task reference without replacing a table or a block of code. */
fun Transaction.insertTaskLink(id: String, title: String): Boolean {
    val parent = selection.start.parent
    if (!parent.isTextblock || parent.type.code || selection.start.start() != selection.end.start()) return false
    val attributes = mapOf("taskId" to JsonPrimitive(id), "fallbackTitle" to JsonPrimitive(title))
    replaceSelection(schema.node("taskReference").create(attributes))
    return true
}
