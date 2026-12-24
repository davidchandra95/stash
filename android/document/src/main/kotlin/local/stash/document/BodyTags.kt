package local.stash.document

import kotlinx.serialization.json.JsonPrimitive

private val phoneTag = Regex("""#[a-zA-Z][a-zA-Z0-9_-]*""")

/** A typed space or Enter finishes a hashtag on the phone. Reading and pasting plain text never do. */
internal fun Transaction.confirmTypedTag(end: Int) {
    val cursor = doc.resolve(end)
    val block = cursor.parent
    if (!block.isTextblock || block.type.code || cursor.parentOffset < 2) return
    val line = block.line()
    val before = cursor.parentOffset
    var start = before
    while (start > 0 && !line[start - 1].isWhitespace()) start--
    if (start == before || line[start] != '#') return
    val word = line.substring(start, before)
    if (!phoneTag.matches(word)) return
    val from = cursor.start() + start
    val marked = block.content.cut(start, before).children.any { child ->
        child.marks.any { it.type.name == "link" || it.type.name == "code" }
    }
    if (!marked) addMark(from, end, schema.mark("bodyTag").create(mapOf("tag" to JsonPrimitive(word.drop(1).lowercase()))))
}

/** An edit can split a marked tag across bold or italic runs. Keep the color only while their
 * combined text still names the same tag, just as the shared library does when saving the note. */
internal fun Transaction.clearBrokenTags(block: Node, start: Int) {
    var position = start
    var name: String? = null
    val text = StringBuilder()
    fun finish() {
        if (name != null && (text.length < 2 || text[0] != '#' || text.substring(1).lowercase() != name)) {
            removeMark(position - text.length, position, schema.mark("bodyTag"))
        }
        text.setLength(0)
    }
    for (child in block.content.children) {
        val tag = if (child.isText) child.marks.firstOrNull { it.type.name == "bodyTag" }?.attrs?.get("tag").string else null
        if (tag != name) finish()
        name = tag
        if (tag != null) text.append(child.text)
        position += child.nodeSize
    }
    finish()
}
