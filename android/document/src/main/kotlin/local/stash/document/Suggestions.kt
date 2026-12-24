package local.stash.document

/** Current word at an empty caret, including queries that contain spaces. */
data class EditorQuery(val from: Int, val to: Int, val text: String, val task: Boolean)

private val mention = Regex("""(?:^|[\s(\[{"'“‘])@([^\n@\uFFFC]{0,60})$""")
private val slash = Regex("""(?:^|\s)/([^/\n\uFFFC]{0,60})$""")

val EditorState.editorQuery: EditorQuery? get() {
    val cursor = selection.cursor ?: return null
    if (!cursor.parent.isTextblock || cursor.parent.type.code || cursor.marks().any { it.type.name == "code" }) return null
    // Only the last 63 characters can matter. Never concatenate an entire long paragraph on each key.
    val end = cursor.parentOffset
    val start = maxOf(0, end - 63)
    val before = cursor.parent.content.cut(start, end).children.joinToString("") {
        it.text ?: if (it.type.name == "hardBreak") "\n" else "\uFFFC"
    }
    val match = mention.find(before) ?: slash.find(before) ?: return null
    val query = match.groupValues[1]
    val trigger = before.length - query.length - 1
    return EditorQuery(cursor.pos - query.length - 1, cursor.pos, query, before[trigger] == '@')
}

fun Transaction.clearQuery(query: EditorQuery) {
    delete(query.from, query.to)
    selection = Selection.text(doc, query.from)
}

/** Append a quote as a new block and leave space to continue writing. */
fun Transaction.appendQuote(value: String, source: String, href: String): Boolean {
    if (value.isBlank()) return false
    val paragraph = schema.node("paragraph")
    val lines = value.lines().filter { it.isNotBlank() }.map { paragraph.create(null, Fragment(schema.text(it))) }
    val link = schema.mark("link").create(mapOf("href" to kotlinx.serialization.json.JsonPrimitive(href)))
    val citation = paragraph.create(null, Fragment(schema.text(source, listOf(link))))
    val quote = schema.node("blockquote").create(null, Fragment(lines + citation))
    val end = doc.content.size
    val empty = doc.lastChild?.let { it.type.name == "paragraph" && it.content.size == 0 } == true
    val pos = if (empty) end - 2 else end
    replaceWith(pos, end, Fragment(listOf(quote, paragraph.create())))
    selection = Selection.atEnd(doc)
    return true
}
