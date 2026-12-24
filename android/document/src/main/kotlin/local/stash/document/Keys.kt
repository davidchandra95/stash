package local.stash.document

import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive

enum class EditorKey { ENTER, SHIFT_ENTER, EXIT_BLOCK, BACKSPACE, DELETE, TAB, SHIFT_TAB }

/**
 * What each editing key does. The first command that applies wins, in the TipTap editor's order.
 * Returns false when the key should fall back to deleting one character, or do nothing.
 */
fun Transaction.press(key: EditorKey): Boolean = when (key) {
    EditorKey.ENTER -> enter()
    EditorKey.SHIFT_ENTER -> insertHardBreak()
    EditorKey.EXIT_BLOCK -> exitBlock()
    EditorKey.BACKSPACE -> backspace()
    EditorKey.DELETE -> forwardDelete()
    EditorKey.TAB -> tab()
    EditorKey.SHIFT_TAB -> shiftTab()
}

private fun Transaction.insertParagraph(pos: Int) {
    insert(pos, schema.node("paragraph").create())
    selection = Selection.text(doc, pos + 1)
}

// Enter

private fun Transaction.enter(): Boolean {
    if (newlineInCode() || enterInSection() || enterAfterHeading()) return true
    val from = selection.start
    if (selection.isEmpty && from.parent.type.name == "paragraph" && from.parent.content.size == 0 && from.depth > 1 &&
        from.node(from.depth - 1).type.name == "blockquote" &&
        from.index(from.depth - 1) == from.node(from.depth - 1).childCount - 1
    ) return liftSelection()
    return enterInList() || newlineInCode() || createParagraphNear() || liftEmptyBlock() || splitBlock()
}

/** In a collapsible section, Enter on the title opens it and an empty last line leaves it. */
private fun Transaction.enterInSection(): Boolean {
    val from = selection.start
    if (!selection.isEmpty && (!from.sameParent(selection.end) || from.parentOffset != 0 ||
            selection.end.parentOffset != from.parent.content.size)) return false
    for (depth in from.depth - 1 downTo 1) {
        val name = from.node(depth).type.name
        if (name == "collapsibleBody") break
        if (name != "collapsibleHeader") continue
        val section = from.node(depth - 1)
        val pos = from.before(depth - 1)
        setNodeMarkup(pos, null, section.attrs + ("collapsed" to JsonPrimitive(false)))
        selection = Selection.near(doc.resolve(pos + section.child(0).nodeSize + 2))
        return true
    }
    if (!selection.isEmpty || from.depth <= 2 || from.parent.type.name != "paragraph" || from.parent.content.size > 0) return false
    val body = from.node(from.depth - 1)
    if (body.type.name != "collapsibleBody" || from.index(from.depth - 1) != body.childCount - 1) return false
    val first = steps.size
    if (body.childCount > 1) delete(from.before(), from.after())
    insertParagraph(mapping(first).map(from.after(from.depth - 2)))
    return true
}

/** Enter at the end of a heading continues with normal text. */
private fun Transaction.enterAfterHeading(): Boolean {
    val from = selection.start
    val to = selection.end
    if (!from.sameParent(to) || from.parent.type.name != "heading") return false
    for (depth in from.depth - 1 downTo 1) {
        if (from.node(depth).type.name == "collapsibleHeader") return false
        if (from.node(depth).type.name == "collapsibleBody") break
    }
    if (!to.parent.content.cut(to.parentOffset).children.all { it.text?.isBlank() == true }) return false
    val first = steps.size
    if (from.pos < to.end()) delete(from.pos, to.end())
    insertParagraph(mapping(first).map(from.after()))
    return true
}

/** Leaves the innermost code block, quote or section. */
private fun Transaction.exitBlock(): Boolean {
    val from = selection.start
    val depth = from.innermost { it.type.name in setOf("codeBlock", "blockquote", "collapsible") } ?: return false
    insertParagraph(from.after(depth))
    return true
}

// Deleting

internal val notNumbered: Attrs = mapOf("numbered" to JsonPrimitive(false), "numberStart" to JsonNull)
internal val Node.isNumbered get() = attrs["numbered"].bool == true

/** Turns a numbered heading or a new code block back into plain writing. */
internal fun Transaction.backspaceBlockStyle(): Boolean {
    val from = selection.start
    if (!selection.isEmpty) return false
    if (from.parentOffset == 0 && from.parent.type.name == "heading" && from.parent.isNumbered) {
        setNodeMarkup(from.before(), null, from.parent.attrs + notNumbered)
        return true
    }
    if (from.parent.type.name == "codeBlock" && (from.pos == 1 || from.parent.content.size == 0)) {
        clearNodes()
        return true
    }
    return false
}
private fun Transaction.backspace() = deleteCells() || backspaceBlockStyle() || backspaceInList() ||
    backspaceAroundQuote() || clearFirstBlock() || deleteSelectionIfAny() || joinBackward() || selectNode(-1)

private fun Transaction.backspaceAroundQuote(): Boolean {
    val from = selection.start
    if (!selection.isEmpty || from.parentOffset > 0 || from.depth == 0) return false
    val parent = from.node(from.depth - 1)
    val index = from.index(from.depth - 1)
    if (index == 0) return false
    if (parent.type.name == "blockquote") return liftSelection()
    val previous = parent.child(index - 1)
    if (previous.type.name != "blockquote" || previous.lastChild?.isTextblock != true) return false
    val target = from.before() - 2
    val content = from.parent.content
    replace(target, from.after(), Slice(content, 0, 0))
    selection = Selection.text(doc, target + content.size)
    return true
}
/** An empty heading or list at the very start becomes a plain paragraph. */
private fun Transaction.clearFirstBlock(): Boolean {
    val anchor = selection.anchorPos
    val parent = anchor.parent
    if (!selection.isEmpty || !parent.isTextblock || parent.type.name == "paragraph" || parent.textContent.isNotEmpty()) return false
    val outer = if (anchor.pos > 0) doc.resolve(anchor.pos - 1).parent else parent
    val atStart = if (outer.type.isolating && outer.childCount == 1) {
        anchor.parentOffset == 0
    } else {
        Selection.atStart(doc).from == anchor.pos
    }
    if (atStart) clearNodes()
    return atStart
}
private fun Transaction.forwardDelete() = deleteCells() || deleteInList() || deleteSelectionIfAny() ||
    deleteCurrentNode() || joinForward() || selectNode(1)

private val character = Regex("\\X")

/** Deletes one visible character, however many units it takes to store. */
fun Transaction.deleteCharacter(direction: Int): Boolean {
    val cursor = selection.cursor ?: return false
    val node = (if (direction < 0) cursor.nodeBefore else cursor.nodeAfter) ?: return false
    val text = node.text
    val size = when {
        text == null -> node.nodeSize
        direction < 0 -> character.findAll(text).last().value.length
        else -> character.find(text)!!.value.length
    }
    delete(cursor.pos - if (direction < 0) size else 0, cursor.pos + if (direction < 0) 0 else size)
    return true
}

// Tab

private fun Transaction.tab(): Boolean {
    if (isActive("codeBlock")) return indentCode()
    if (isActive("table")) return moveToCell(1) || addRowAndEnter()
    if (isActive("mixedListItem")) sinkListItem() else insertText("\t")
    return true
}
private fun Transaction.shiftTab(): Boolean {
    if (isActive("codeBlock")) return outdentCode()
    if (isActive("table")) {
        moveToCell(-1)
        return true
    }
    if (isActive("mixedListItem")) return liftListItem()
    val from = selection.start
    if (from.nodeBefore?.text?.endsWith("\t") == true) delete(from.pos - 1, from.pos)
    return true
}

private class CodeLines(val base: Int, val text: String, val starts: List<Int>)
private fun Transaction.codeLines(): CodeLines? {
    val from = selection.start
    val to = selection.end
    if (!from.parent.type.code || !from.sameParent(to)) return null
    val text = from.parent.textContent
    val start = text.lastIndexOf('\n', from.parentOffset - 1) + 1
    val starts = listOf(start) + (start + 1 until to.parentOffset).filter { text[it - 1] == '\n' }
    return CodeLines(from.start(), text, starts)
}
private fun Transaction.indentCode(): Boolean {
    val lines = codeLines() ?: return false
    if (selection.isEmpty) {
        insertText("\t")
        return true
    }
    for (start in lines.starts.asReversed()) {
        replaceWith(lines.base + start, lines.base + start, Fragment(schema.text("\t")))
    }
    return true
}
private fun Transaction.outdentCode(): Boolean {
    val lines = codeLines() ?: return false
    for (start in lines.starts.asReversed()) {
        val line = lines.text.substring(start)
        val indent = if (line.startsWith("\t")) 1 else line.take(4).takeWhile { it == ' ' }.length
        if (indent > 0) delete(lines.base + start, lines.base + start + indent)
    }
    return true
}
