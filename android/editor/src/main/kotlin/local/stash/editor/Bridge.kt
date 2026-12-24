package local.stash.editor

import local.stash.document.EditorKey
import local.stash.document.NoteEditor
import local.stash.document.Selection
import local.stash.document.deleteCharacter
import local.stash.document.press
import local.stash.document.replaceText

/** Text the keyboard changed: what was between [from] and [to] of the shown text is now [text]. */
class NativeEdit(val from: Int, val to: Int, val text: String, val forward: Boolean = false)

fun NoteEditor.key(key: EditorKey, time: Long = now()) {
    if (press(key, time)) return
    if (key == EditorKey.BACKSPACE) perform(time) { deleteCharacter(-1) }
    if (key == EditorKey.DELETE) perform(time) { deleteCharacter(1) }
}
fun now() = System.nanoTime() / 1_000_000

/**
 * Repeats on the note what the keyboard did to the text. The note's own rules decide the result, and
 * the view then shows that.
 */
fun NoteEditor.apply(edit: NativeEdit, shown: Projection, base: Int, time: Long) {
    val from = base + shown.doc(edit.from)
    val to = base + shown.doc(edit.to)
    // A keyboard can replace a range without first selecting it. Show hidden text before editing across it.
    if (!shown.preview && from < to && reveal(from, to)) return
    val selection = state.selection
    val selected = shown.range(selection, base)
    val isSelected = !selection.isEmpty && selected.from == edit.from && selected.to == edit.to
    if (!isSelected && edit.from != edit.to && edit.text.isEmpty()) {
        val removed = shown.substring(edit.from, edit.to)
        if (removed == "\n" || removed.codePointCount(0, removed.length) == 1) {
            // One key press, which can also mean leaving a list or joining blocks.
            if (edit.forward) {
                if (selected != IntRange2(edit.from, edit.from)) select(Selection.near(state.doc, from))
                return key(EditorKey.DELETE, time)
            }
            if (selected != IntRange2(edit.to, edit.to)) select(Selection.near(state.doc, to))
            return key(EditorKey.BACKSPACE, time)
        }
    }
    if (edit.text.isEmpty()) {
        if (isSelected) return key(EditorKey.BACKSPACE, time)
        perform(time) { replaceText(from, to, "") }
        return
    }
    if (isSelected && selection.kind != Selection.Kind.TEXT && edit.text != "\n") {
        perform(time) { insertText(edit.text); true }
        return
    }
    // A keyboard can send a word and the space after it at once. Shortcuts look at single characters.
    val last = edit.text.last()
    val head = if (last == '\n' || last == ' ' && edit.text.length > 1) edit.text.dropLast(1) else edit.text
    if (head.isNotEmpty()) type(head, from, to, time)
    if (last == '\n') {
        if (head.isEmpty() && selected != IntRange2(edit.from, edit.to)) select(from, to)
        press(EditorKey.ENTER, time)
    } else if (head.length < edit.text.length) {
        val at = state.selection
        type(" ", at.from, at.to, time)
    }
}

/** The part of the text that has to change, found by comparing blocks. */
class Update(val from: Int, val tail: Int, val first: Int, val last: Int)

/**
 * Compares two versions of the text. [touched] is what the keyboard already changed, in places of the old one.
 * [Update.tail] is how much stays after the changed part, and blocks [Update.first] until [Update.last] go in.
 */
fun update(old: Projection, new: Projection, touched: IntRange2?): Update {
    val a = old.blocks
    val b = new.blocks
    fun same(x: Block, y: Block) = x.node === y.node && x.style == y.style
    val limit = minOf(a.size, b.size)
    var start = 0
    while (start < limit && same(a[start], b[start])) start++
    var tail = 0
    while (tail < limit - start && same(a[a.size - 1 - tail], b[b.size - 1 - tail])) tail++
    if (touched != null) {
        start = minOf(start, old.indexAtText(touched.from))
        tail = minOf(tail, a.size - 1 - old.indexAtText(touched.to))
    }
    // The last block has no line ending yet that a block after it could follow.
    if (start == a.size && start > 0) start--
    start = minOf(start, b.size - 1)
    tail = minOf(tail, b.size - start)
    val last = b.size - tail
    return Update(b[start].start, if (tail == 0) 0 else new.length - b[last].start, start, last)
}
