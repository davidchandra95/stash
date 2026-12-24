package local.stash.document

import kotlinx.serialization.json.JsonPrimitive

/*
 * Changes that start in the view: typed text, paste, and taps on checkboxes and sections.
 */

private const val LINE_ENDS = "\n\r\u000B\u000C\u0085\u2028\u2029"

/** Replaces a range the way typing does, keeping nearby formatting. */
fun Transaction.replaceText(from: Int, to: Int, text: String): Boolean {
    // Moving the selection forgets formatting chosen for the next typed text.
    if (selection.kind != Selection.Kind.TEXT || selection.from != from || selection.to != to) {
        selection = Selection.text(doc, from, to)
    }
    if (text.isEmpty()) return press(EditorKey.BACKSPACE)
    if (text.any { it in LINE_ENDS }) return insertPlainText(text)
    insertText(text)
    return true
}

/** Inserts text from another app. Each line becomes a block, or a line of code. */
fun Transaction.insertPlainText(text: String): Boolean {
    if (selection.headPos.parent.type.code && selection.headPos.sameParent(selection.anchorPos)) {
        insertText(text.replace("\r\n", "\n").replace("\r", "\n"))
        return true
    }
    val lines = text.replace("\r\n", "\n").split(*LINE_ENDS.toCharArray())
    for ((index, line) in lines.withIndex()) {
        if (index > 0 && !(splitListItem() || splitBlock())) return true
        if (line.isNotEmpty()) insertText(line)
    }
    return true
}

fun Transaction.paste(slice: Slice): Boolean {
    if (pasteIntoTable(slice)) return true
    val count = steps.size
    var last = slice.content.last
    var parent: Node? = null
    repeat(slice.openEnd) {
        parent = last
        last = last?.lastChild
    }
    val range = selection.wholeTables
    replaceRange(range.from, range.to, slice)
    selectInsertionEnd(count, if (last?.isInline ?: parent?.isTextblock ?: false) -1 else 1)
    return true
}

/** Empty spreadsheet fields matter. A final line ending terminates the last row. */
fun Transaction.pasteSpreadsheet(text: String, tabular: Boolean = false): Boolean {
    if ((!isInTable && !tabular) || isInCode || '\t' !in text) return false
    val lines = text.replace("\r\n", "\n").replace('\r', '\n').removeSuffix("\n").split('\n')
    return pasteRows(lines.map { it.split('\t') })
}

/** Pastes rows of text, such as cells from a spreadsheet. Outside a table they become a new one. */
fun Transaction.pasteRows(rows: List<List<String>>): Boolean {
    val content = Fragment(
        rows.map { row ->
            val cells = row.map { text ->
                val inline = if (text.isEmpty()) Fragment.EMPTY else Fragment(schema.text(text))
                schema.node("tableCell").create(null, Fragment(schema.node("paragraph").create(null, inline)))
            }
            schema.node("tableRow").create(null, Fragment(cells))
        },
    )
    if (isInTable) return pasteIntoTable(Slice(content, 0, 0))
    // Rows of different lengths are filled up when the edit is finished.
    replaceSelection(schema.node("table").create(null, content), inheritMarks = false)
    return true
}

private val Transaction.isInCode get() = selection.kind != Selection.Kind.CELLS && selection.headPos.parent.type.code

/** Adds a divider and continues writing below it. */
fun Transaction.insertDivider(): Boolean {
    if (isInCode) return false
    replaceSelection(schema.node("horizontalRule").create(), inheritMarks = false)
    return true
}

class NoteImage(val src: String, val name: String)

/** Adds images at a position, or in place of the selection. */
fun Transaction.insertImages(images: List<NoteImage>, at: Int? = null): Boolean {
    if (at != null) selection = Selection.near(doc, at)
    if (isInCode) return false
    val type = schema.node("image")
    for (image in images) {
        // The image just added is selected. The next one goes after it.
        if (selection.node?.type === type) selection = Selection.text(doc, selection.to)
        val attrs = mapOf("src" to JsonPrimitive(image.src), "alt" to JsonPrimitive(image.name), "width" to JsonPrimitive(360))
        replaceSelection(type.create(attrs), inheritMarks = false)
    }
    return true
}

/** Changes attributes of the block or inline item at a position. */
fun Transaction.setAttributes(pos: Int, attrs: Attrs): Boolean {
    val node = doc.nodeAt(pos)
    if (node == null || node.isText) return false
    val original = selection
    setNodeMarkup(pos, null, node.attrs + attrs)
    // Replacing an inline item in place must not move the caret.
    if (node.isLeaf) {
        selection = if (original.kind == Selection.Kind.NODE && original.from == pos) {
            Selection.node(doc, pos)
        } else {
            Selection.text(doc, original.anchor, original.head)
        }
    }
    return true
}

fun Node.copySlice(from: Int, to: Int): Slice = slice(from, to)
fun Node.copySlice(selection: Selection): Slice =
    selection.cells?.slice() ?: selection.wholeTables.let { slice(it.from, it.to) }
