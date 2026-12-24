package local.stash.document

import java.util.regex.Pattern
import kotlinx.serialization.json.JsonPrimitive

/**
 * Markdown and typography shortcuts, applied as the last character is typed.
 * Follows the rules of the TipTap editor so all apps turn the same text into the same note.
 */
private class Shortcut(
    /** Characters that can complete the shortcut. Other keystrokes skip the pattern entirely. */
    val endings: String,
    pattern: String,
    /** Returns false when the shortcut does not apply here. */
    val apply: Transaction.(ShortcutMatch) -> Boolean,
) {
    val pattern: Pattern = Pattern.compile("$pattern\\z")
}

private class ShortcutMatch(
    /** The matched text, including the character that is not in the note yet. */
    val text: String,
    val group: String?,
    val groupOffset: Int,
    val from: Int,
    val to: Int,
)

/** What JavaScript counts as space. Java and Android each have their own idea of `\s`. */
private const val SPACES = " \t\n\u000B\u000C\r\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF"
private const val S = "[$SPACES]"
/** Stands for an inline item that is not text. */
private const val ITEM = '\uFFFC'

private val shortcuts: List<Shortcut> by lazy {
    val space = " \n\t\u00A0"
    val opening = "(?:^|[$SPACES\\{\\[(<'\"\u2018\u201C])"
    fun swap(endings: String, pattern: String, replacement: String) =
        Shortcut(endings, pattern) { replaceShortcut(it, replacement) }
    val marks = listOf(
        Triple("bold", "*", 2), Triple("bold", "_", 2), Triple("italic", "*", 1), Triple("italic", "_", 1),
        Triple("strike", "~", 2), Triple("highlight", "=", 2),
    )
    listOf(
        swap("-", "--", "—"), swap(".", "\\.\\.\\.", "…"),
        swap("\"", "$opening(\")", "“"), swap("\"", "\"", "”"),
        swap("'", "$opening(')", "‘"), swap("'", "'", "’"),
        swap("-", "<-", "←"), swap(">", "->", "→"), swap(")", "\\(c\\)", "©"), swap(")", "\\(tm\\)", "™"),
        swap(")", "\\(sm\\)", "℠"), swap(")", "\\(r\\)", "®"), swap(space, "(?:^|$S)(1/2)$S", "½"),
        swap("-", "\\+/-", "±"), swap("=", "!=", "≠"), swap("<", "<<", "«"), swap(">", ">>", "»"),
        swap("0123456789", "[0-9]+$S?([*x])$S?[0-9]+", "×"), swap("2", "\\^2", "²"), swap("3", "\\^3", "³"),
        swap(space, "(?:^|$S)(1/4)$S", "¼"), swap(space, "(?:^|$S)(3/4)$S", "¾"),
        Shortcut(space, "^(#{1,6})$S") { headingShortcut(it) },
        Shortcut(space, "^([0-9]+)[.)]$S") { numberShortcut(it) },
        Shortcut(space, "^[-+*]$S") { listShortcut(it, ListKind.BULLET) },
        Shortcut(space, "^\\[([ x/]?)\\]$S") { listShortcut(it, ListKind.TASK) },
        Shortcut(space, "^$S*>$S") { quoteShortcut(it) },
        Shortcut(space, "^(?:```|~~~)([a-z]+)?$S") { match ->
            blockShortcut(match, "codeBlock", match.group?.let { mapOf("language" to JsonPrimitive(it)) }.orEmpty())
        },
        Shortcut("-$space", "^(?:---|—-|___$S|\\*\\*\\*$S)") { dividerShortcut(it) },
    ) + marks.map { (name, sign, count) ->
        val fence = (if (sign == "*") "\\*" else sign).repeat(count)
        Shortcut(sign, "(?:^|$S)$fence(?!$S+$fence)([^$sign]+)$fence") { markShortcut(it, name) }
    } + Shortcut("`", "(?<!`)`([^`]+)`") { markShortcut(it, "code") }
}

/** Applies the shortcut that typing [text] would complete, if there is one. */
internal fun Transaction.applyShortcut(from: Int, to: Int, text: String): Boolean {
    val position = doc.resolve(from)
    val ending = text.lastOrNull() ?: return false
    if (!position.parent.isTextblock || position.parent.type.code) return false
    if ((position.nodeBefore ?: position.nodeAfter)?.marks.orEmpty().any { it.type.name == "code" }) return false
    val candidates = shortcuts.filter { ending in it.endings }
    if (candidates.isEmpty()) return false

    // Inline items take one position, so stand in one character for each. No shortcut may span one.
    val start = maxOf(0, position.parentOffset - 500)
    val line = position.parent.content.cut(start, position.parentOffset).children
        .joinToString("") { it.text ?: ITEM.toString().repeat(it.nodeSize) } + text
    for (shortcut in candidates) {
        val found = shortcut.pattern.matcher(line)
        if (!found.find() || ITEM in found.group()) continue
        val group = if (found.groupCount() > 0) found.group(1) else null
        val match = ShortcutMatch(
            found.group(), group, if (group == null) 0 else found.start(1) - found.start(),
            from - (found.group().length - text.length), to,
        )
        val count = steps.size
        if (shortcut.apply(this, match) && steps.size > count) return true
        if (steps.size > count) invalidEdit("A shortcut stopped partway")
    }
    return false
}

private fun Transaction.replaceShortcut(match: ShortcutMatch, replacement: String): Boolean {
    var text = replacement
    var start = match.from
    if (match.group != null) {
        text += match.text.substring(match.groupOffset + match.group.length)
        start += match.groupOffset
        if (start > match.to) {
            text = match.text.substring(match.groupOffset - (start - match.to), match.groupOffset) + text
            start = match.to
        }
    }
    val from = doc.resolve(start)
    val marks = storedMarks
        ?: if (start == match.to) from.marks() else from.marksAcross(doc.resolve(match.to)).orEmpty()
    replaceRangeWith(start, match.to, schema.text(text, marks))
    return true
}

private fun Transaction.headingShortcut(match: ShortcutMatch): Boolean {
    val level = mapOf("level" to JsonPrimitive(match.group!!.length))
    val heading = schema.node("heading")
    val from = selection.start
    val parent = from.parent
    if (parent.type.name == "paragraph" && from.depth >= 2 && from.node(from.depth - 1).isListItem &&
        from.index(from.depth - 1) == 0
    ) {
        // A heading cannot be a list item, so the item becomes the heading and keeps its number.
        val numbered = from.node(from.depth - 1).listKind == ListKind.NUMBER && from.depth == 3
        val item = from.before(from.depth - 1)
        val first = steps.size
        delete(match.from, match.to)
        unwrapItem(mapping(first).map(item))
        val block = selection.start
        val attrs = heading.ownAttributes(block.parent.attrs) + level + ("numbered" to JsonPrimitive(numbered))
        setNodeMarkup(block.before(), heading, attrs)
        return true
    }
    if (parent.type === heading && parent.isNumbered) {
        delete(match.from, match.to)
        setNodeMarkup(from.before(), heading, parent.attrs + level)
        return true
    }
    return blockShortcut(match, "heading", level)
}

private fun Transaction.numberShortcut(match: ShortcutMatch): Boolean {
    val from = selection.start
    if (from.parent.type.name == "heading" && from.depth == 1) {
        if (from.parent.isNumbered) return false
        delete(match.from, match.to)
        setNodeMarkup(from.before(), null, from.parent.attrs + ("numbered" to JsonPrimitive(true)))
        return true
    }
    // A number too long to store is ordinary text.
    return listShortcut(match, ListKind.NUMBER, match.group!!.toIntOrNull() ?: return false)
}

private fun Transaction.listShortcut(match: ShortcutMatch, kind: ListKind, start: Int? = null): Boolean {
    delete(match.from, match.to)
    setListKind(kind, start)
    updateItem(mapOf("checked" to JsonPrimitive(match.group == "x"), "doing" to JsonPrimitive(match.group == "/")))
    return true
}

private fun Transaction.quoteShortcut(match: ShortcutMatch): Boolean {
    val quote = schema.node("blockquote")
    if (doc.resolve(match.from).blockRange()?.findWrapping(quote) == null) return false
    delete(match.from, match.to)
    val range = doc.resolve(match.from).blockRange()
    wrap(range!!, range.findWrapping(quote) ?: invalidEdit("The text cannot become a quote"))
    if (doc.resolve(match.from - 1).nodeBefore?.type === quote && doc.canJoin(match.from - 1)) join(match.from - 1)
    return true
}

private fun Transaction.blockShortcut(match: ShortcutMatch, name: String, attrs: Attrs): Boolean {
    val from = doc.resolve(match.from)
    val type = schema.node(name)
    val index = from.index(from.depth - 1)
    if (!from.node(from.depth - 1).canReplaceWith(index, index + 1, type)) return false
    delete(match.from, match.to)
    setBlockType(match.from, match.from, type, attrs)
    return true
}

private fun Transaction.dividerShortcut(match: ShortcutMatch): Boolean {
    val first = steps.size
    insert(match.from - 1, schema.node("horizontalRule").create())
    val moved = mapping(first)
    delete(moved.map(match.from), moved.map(match.to))
    return true
}

private fun Transaction.markShortcut(match: ShortcutMatch, name: String): Boolean {
    val type = schema.mark(name)
    val length = match.group!!.length
    val start = match.from + match.text.indexOfFirst { !it.isWhitespace() && it != '\uFEFF' }
    val textStart = match.from + match.groupOffset
    val textEnd = textStart + length
    var blocked = false
    doc.nodesBetween(match.from, match.to) { node, pos, _, _ ->
        if (node.isInline && pos + node.nodeSize > textStart &&
            node.marks.any { it.type !== type && it.type.excludes(type) }
        ) blocked = true
        true
    }
    if (blocked) return false
    if (textEnd < match.to) delete(textEnd, match.to)
    if (textStart > start) delete(start, textStart)
    addMark(start, start + length, type.create())
    storedMarks = (storedMarks ?: selection.headPos.marks()).filter { it.type !== type }
    return true
}
