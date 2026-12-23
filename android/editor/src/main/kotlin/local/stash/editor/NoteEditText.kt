package local.stash.editor

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.os.Bundle
import android.os.PersistableBundle
import android.text.Editable
import android.text.InputType
import android.text.Spannable
import android.text.Spanned
import android.text.TextWatcher
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputConnectionWrapper
import android.view.inputmethod.TextAttribute
import android.widget.EditText
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import local.stash.document.EditorKey
import local.stash.document.Node
import local.stash.document.Selection
import local.stash.document.Slice
import local.stash.document.copySlice
import local.stash.document.insertPlainText
import local.stash.document.isTable
import local.stash.document.paste
import local.stash.document.press
import local.stash.document.setAttributes

/**
 * The keyboard edits the text of a plain [EditText]. Each finished edit is repeated on the
 * note, and whatever the note then looks like is put back as the smallest change. Ordinary typing changes
 * nothing back, so the keyboard never loses the word it is composing.
 */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
class NoteEditText(context: Context, val host: NoteView, container: Node, var base: Int, private val header: Boolean? = null) : EditText(context) {
    private val editor get() = host.editor
    var projection = Projection(container, header)
        private set
    private var ready = false
    private var applying = false
    private var batch = 0
    private var forward = false

    private class Pending(var from: Int, var oldTo: Int, var newTo: Int)
    private var pending: Pending? = null
    /** Held still while a word is composed, so that undo takes the word back as one. */
    private var composingSince: Long? = null
    private val clip = Rect()
    private val fill = Paint()

    init {
        inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_MULTI_LINE or
            InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
        imeOptions = EditorInfo.IME_FLAG_NO_EXTRACT_UI
        background = null
        setPadding(0, 0, 0, 0)
        includeFontPadding = false
        textSize = if (header == null) 17f else 15.5f
        setTextColor(host.look.ink)
        setHintTextColor(host.look.secondary)
        typeface = host.look.font(400, false, false)
        isSaveEnabled = false
        gravity = android.view.Gravity.TOP
        breakStrategy = android.graphics.text.LineBreaker.BREAK_STRATEGY_SIMPLE
        hyphenationFrequency = android.text.Layout.HYPHENATION_FREQUENCY_NONE
        setEditableFactory(NoteText.Factory)
        val text = NoteText(projection.allText())
        for (block in projection.blocks) for (span in spans(block)) text.setSpan(span.span, span.from, span.to, span.flags)
        setText(text, BufferType.EDITABLE)
        addTextChangedListener(Watcher())
        ready = true
    }

    private inner class Watcher : TextWatcher {
        override fun beforeTextChanged(s: CharSequence, start: Int, count: Int, after: Int) {
            if (applying) return
            val change = pending
            if (change == null) {
                pending = Pending(start, start + count, start + after)
                return
            }
            // Widen the range in places of the text before the first change.
            val shift = change.newTo - change.oldTo
            val end = maxOf(change.newTo, start + count)
            change.oldTo = end - shift
            change.newTo = end + after - count
            change.from = minOf(change.from, start)
        }
        override fun onTextChanged(s: CharSequence, start: Int, before: Int, count: Int) = Unit
        override fun afterTextChanged(s: Editable) {
            if (!applying && batch == 0) post { sync() }
        }
    }

    // From the keyboard to the note

    private inline fun <T> together(edit: () -> T): T {
        batch++
        try {
            return edit()
        } finally {
            batch--
            sync()
        }
    }
    fun sync() {
        if (batch > 0 || applying) return
        val change = pending
        val text = text
        val composing = BaseInputConnection.getComposingSpanStart(text) >= 0
        if (change == null) {
            if (!composing) composingSince = null
            return selectionMoved(now = true)
        }
        val old = projection.substring(change.from, change.oldTo)
        var from = 0
        val new = text.substring(change.from, change.newTo)
        // What replaces a selection is new, even where it happens to have the same letters.
        val selected = projection.range(editor.state.selection, base)
        val whole = selected.from != selected.to && selected == IntRange2(change.from, change.oldTo)
        while (!whole && from < minOf(old.length, new.length) && old[from] == new[from]) from++
        var end = 0
        while (!whole && end < minOf(old.length, new.length) - from && old[old.length - 1 - end] == new[new.length - 1 - end]) end++
        val time = composingSince ?: now()
        composingSince = if (composing) time else null
        val touched = IntRange2(change.from, change.oldTo)
        if (whole || from + end < maxOf(old.length, new.length)) {
            val edit = NativeEdit(change.from + from, change.from + old.length - end, new.substring(from, new.length - end), forward)
            host.quietly { editor.apply(edit, projection, base, time) }
        }
        pending = null
        val rewritten = host.show(this, touched)
        // Where the caret goes is the keyboard's choice within a line, and the note's across lines.
        if (rewritten || '\n' in old || '\n' in new) {
            composingSince = null
            host.showSelection()
        } else {
            selectionMoved(now = true)
        }
        host.changed()
    }

    /** Shows another version of this part of the note. Returns whether the text itself had to change. */
    fun show(container: Node, base: Int, touched: IntRange2? = null): Boolean {
        this.base = base
        if (container === projection.container && touched == null) return false
        val next = Projection(container, header)
        val update = update(projection, next, touched)
        projection = next
        applying = true
        beginBatchEdit()
        val text = text
        val to = text.length - update.tail
        val wanted = buildString {
            for (index in update.first until update.last) {
                append(next.blocks[index].text)
                if (index < next.blocks.size - 1) append('\n')
            }
        }
        var start = 0
        val room = minOf(wanted.length, to - update.from)
        while (start < room && text[update.from + start] == wanted[start]) start++
        var end = 0
        while (end < room - start && text[to - 1 - end] == wanted[wanted.length - 1 - end]) end++
        val rewritten = update.from + start < to - end || start + end < wanted.length
        if (rewritten) {
            BaseInputConnection.removeComposingSpans(text)
            text.replace(update.from + start, to - end, wanted, start, wanted.length - end)
        }
        restyle(text, update)
        endBatchEdit()
        applying = false
        // The keyboard is not told to start over. That loses keys that were pressed quickly, and stops a held Backspace.
        return rewritten
    }

    private fun spans(block: Block): List<Placed> = buildList {
        val last = block === projection.blocks.last()
        val flags = if (last) Spanned.SPAN_INCLUSIVE_INCLUSIVE else Spanned.SPAN_INCLUSIVE_EXCLUSIVE
        add(Placed(BlockSpan(block.style, host.look), block.start, block.end + if (last) 0 else 1, flags))
        if (block.node.isTable) add(Placed(TableSpan(host.tableHeight(block)), block.start, block.end))
        else if (!block.isText) add(Placed(LeafSpan(block.node.type.name), block.start, block.end))
        for (run in block.runs) {
            if (run.marks.isNotEmpty()) add(Placed(MarkSpan(run.marks, host.look), block.start + run.from, block.start + run.to))
            if (run.leaf != null) add(Placed(LeafSpan(run.leaf.string("fallbackTitle") ?: run.leaf.type.name), block.start + run.from, block.start + run.to))
        }
    }
    private data class Placed(val span: Any, val from: Int, val to: Int, val flags: Int = Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)

    private fun restyle(text: Spannable, update: Update) {
        // The text also moves the styles of the blocks beside a change, and drops the one of an empty last line.
        val blocks = projection.blocks
        val range = maxOf(0, update.first - 1)..minOf(blocks.size - 1, update.last)
        val from = blocks[range.first].start
        val to = minOf(text.length, blocks[range.last].end + 1)
        val wanted = range.flatMapTo(LinkedHashSet()) { spans(blocks[it]) }
        for (span in text.getSpans(from, to, NoteSpan::class.java)) {
            val placed = Placed(span, text.getSpanStart(span), text.getSpanEnd(span), text.getSpanFlags(span) and Spanned.SPAN_POINT_MARK_MASK)
            // Spans of the blocks around this part only touch its edges.
            if (placed.to <= from && placed.from < from || placed.from >= to && placed.to > to) continue
            if (!wanted.remove(placed)) text.removeSpan(span)
        }
        for (span in wanted) text.setSpan(span.span, span.from, span.to, span.flags)
        if (range.last < blocks.size - 1 && blocks.last().length == 0) {
            val last = spans(blocks.last()).single()
            val shown = text.getSpans(last.from, last.to, BlockSpan::class.java).filter { text.getSpanStart(it) == last.from }
            for (span in shown) if (span !== shown.firstOrNull { it == last.span }) text.removeSpan(span)
            if (last.span !in shown) text.setSpan(last.span, last.from, last.to, last.flags)
        }
    }
    override fun onDraw(canvas: Canvas) {
        drawBackgrounds(canvas)
        super.onDraw(canvas)
    }
    private fun drawBackgrounds(canvas: Canvas) {
        val layout = layout ?: return
        val text = text
        if (!canvas.getClipBounds(clip)) return
        val from = layout.getLineStart(layout.getLineForVertical(clip.top))
        val to = layout.getLineEnd(layout.getLineForVertical(clip.bottom))
        for (span in text.getSpans(from, to, MarkSpan::class.java)) {
            fill.color = span.background ?: continue
            val start = maxOf(text.getSpanStart(span), from)
            val end = minOf(text.getSpanEnd(span), to)
            for (line in layout.getLineForOffset(start)..layout.getLineForOffset(end)) {
                val lineStart = layout.getLineStart(line)
                val lineEnd = layout.getLineEnd(line)
                val first = maxOf(start, lineStart)
                if (first >= minOf(end, lineEnd)) continue
                val left = layout.getPrimaryHorizontal(first)
                val right = if (end < lineEnd) layout.getPrimaryHorizontal(end) else layout.getLineRight(line)
                val block = text.getSpans(first, first, BlockSpan::class.java).lastOrNull { text.getSpanStart(it) <= first }
                val top = layout.getLineTop(line) + if (block != null && lineStart <= text.getSpanStart(block)) block.before else 0
                val bottom = layout.getLineBottom(line) - if (block != null && lineEnd >= text.getSpanEnd(block)) block.after else 0
                canvas.drawRect(minOf(left, right), top.toFloat(), maxOf(left, right), bottom.toFloat(), fill)
            }
        }
    }

    /** Makes room for tables that changed their height. */
    fun fitTables() {
        val text = text
        for (block in projection.blocks) {
            if (!block.node.isTable) continue
            val wanted = TableSpan(host.tableHeight(block))
            val shown = text.getSpans(block.start, block.end, TableSpan::class.java).singleOrNull()
            if (shown == wanted) continue
            applying = true
            if (shown != null) text.removeSpan(shown)
            text.setSpan(wanted, block.start, block.end, Spanned.SPAN_EXCLUSIVE_EXCLUSIVE)
            applying = false
        }
    }
    /** What differs between the shown text and a fresh one, for the checks. */
    fun problem(): String? {
        val text = text
        val expected = projection.allText()
        if (text.toString() != expected) return "text differs\n  note ${expected.takeLast(300)}\n  view ${text.takeLast(300)}"
        val wanted = projection.blocks.flatMap(::spans).toSet()
        val shown = text.getSpans(0, text.length, NoteSpan::class.java)
            .map { Placed(it, text.getSpanStart(it), text.getSpanEnd(it), text.getSpanFlags(it) and Spanned.SPAN_POINT_MARK_MASK) }
        if (shown.toSet() != wanted || shown.size != wanted.size) {
            return "styles differ\n  missing ${wanted - shown.toSet()}\n  extra ${shown.toSet() - wanted}\n  ${shown.size} of ${wanted.size}"
        }
        return null
    }

    // Selection

    override fun onSelectionChanged(selStart: Int, selEnd: Int) {
        super.onSelectionChanged(selStart, selEnd)
        if (ready && !applying && batch == 0 && pending == null) selectionMoved()
    }
    private fun selectionMoved(now: Boolean = false) {
        if (!isFocused || selectionStart < 0) return
        val from = minOf(selectionStart, selectionEnd)
        val to = maxOf(selectionStart, selectionEnd)
        if (projection.range(editor.state.selection, base) == IntRange2(from, to) && host.home() === this) return
        val selection = projection.selection(from, to, base)(editor.state.selection)
        host.quietly { editor.select(selection) }
        if (host.home() !== this || (now || from == to) && projection.range(selection, base) != IntRange2(from, to)) {
            // Not in the middle of a tap or a drag, which still works on this selection.
            if (now) host.showSelection() else post { host.showSelection() }
        }
        host.changed()
    }
    fun showSelection(selection: Selection) {
        val range = projection.range(selection, base)
        if (range.from == selectionStart && range.to == selectionEnd) return
        applying = true
        setSelection(range.from, range.to)
        applying = false
    }

    // The keyboard

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? =
        super.onCreateInputConnection(outAttrs)?.let { Connection(it) }

    private inner class Connection(target: InputConnection) : InputConnectionWrapper(target, true) {
        private var open = 0
        override fun beginBatchEdit(): Boolean {
            batch++
            open++
            return super.beginBatchEdit()
        }
        override fun endBatchEdit(): Boolean {
            val more = super.endBatchEdit()
            if (open > 0) {
                open--
                batch--
                sync()
            }
            return more
        }
        override fun closeConnection() {
            batch -= open
            open = 0
            super.closeConnection()
            sync()
        }
        override fun commitText(text: CharSequence, position: Int) = together { super.commitText(text, position) }
        override fun commitText(text: CharSequence, position: Int, attribute: TextAttribute?) =
            together { super.commitText(text, position, attribute) }
        override fun setComposingText(text: CharSequence, position: Int) = together { super.setComposingText(text, position) }
        override fun setComposingText(text: CharSequence, position: Int, attribute: TextAttribute?) =
            together { super.setComposingText(text, position, attribute) }
        override fun finishComposingText() = together { super.finishComposingText() }
        override fun setComposingRegion(start: Int, end: Int) = together { super.setComposingRegion(start, end) }
        override fun setSelection(start: Int, end: Int) = together { super.setSelection(start, end) }
        override fun replaceText(start: Int, end: Int, text: CharSequence, position: Int, attribute: TextAttribute?) =
            together { super.replaceText(start, end, text, position, attribute) }
        override fun deleteSurroundingText(before: Int, after: Int) = deleting(before, after) { super.deleteSurroundingText(before, after) }
        override fun deleteSurroundingTextInCodePoints(before: Int, after: Int) =
            deleting(before, after) { super.deleteSurroundingTextInCodePoints(before, after) }
        private fun deleting(before: Int, after: Int, delete: () -> Boolean): Boolean {
            // There is nothing in the text before the first block, but the note can still leave a list there.
            if (before > 0 && after == 0 && selectionStart == 0 && selectionEnd == 0) {
                host.key(EditorKey.BACKSPACE)
                return true
            }
            if (before == 0 && after > 0 && selectionStart == length() && selectionEnd == length()) {
                host.key(EditorKey.DELETE)
                return true
            }
            forward = before == 0
            return together(delete).also { forward = false }
        }
        override fun performContextMenuAction(id: Int) = onTextContextMenuItem(id)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (event.isCtrlPressed && keyCode == KeyEvent.KEYCODE_Z) {
            if (event.isShiftPressed) host.redo() else host.undo()
            return true
        }
        if (keyCode == KeyEvent.KEYCODE_TAB) return true.also { host.key(if (event.isShiftPressed) EditorKey.SHIFT_TAB else EditorKey.TAB) }
        if (keyCode == KeyEvent.KEYCODE_ENTER && event.isShiftPressed) return true.also { host.key(EditorKey.SHIFT_ENTER) }
        if (keyCode == KeyEvent.KEYCODE_DEL && selectionStart == 0 && selectionEnd == 0) return true.also { host.key(EditorKey.BACKSPACE) }
        forward = keyCode == KeyEvent.KEYCODE_FORWARD_DEL
        return together { super.onKeyDown(keyCode, event) }.also { forward = false }
    }
    fun finishComposing() {
        BaseInputConnection.removeComposingSpans(text)
        composingSince = null
    }

    // Copy and paste

    override fun onTextContextMenuItem(id: Int): Boolean {
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        when (id) {
            android.R.id.undo -> host.undo()
            android.R.id.redo -> host.redo()
            android.R.id.copy, android.R.id.cut -> {
                val slice = editor.state.doc.copySlice(editor.state.selection)
                val clip = ClipData("Note", arrayOf(ClipDescription.MIMETYPE_TEXT_PLAIN), ClipData.Item(plainText(slice)))
                val json = slice.json.toString()
                // Larger ones do not fit through the clipboard.
                if (json.length < 200_000) clip.description.extras = PersistableBundle().apply { putString(SLICE, json) }
                clipboard.setPrimaryClip(clip)
                if (id == android.R.id.cut) host.key(EditorKey.BACKSPACE) else setSelection(selectionEnd)
            }
            android.R.id.paste, android.R.id.pasteAsPlainText -> {
                val clip = clipboard.primaryClip ?: return true
                val json = clip.description.extras?.getString(SLICE).takeIf { id == android.R.id.paste }
                editor.closeUndoGroup()
                if (json != null) {
                    host.perform { paste(Slice.read(Json.parseToJsonElement(json))) }
                } else {
                    val text = clip.getItemAt(0)?.coerceToText(context)?.toString().orEmpty()
                    host.perform {
                        if (!selection.isEmpty) press(EditorKey.BACKSPACE)
                        insertPlainText(text)
                    }
                }
                editor.closeUndoGroup()
            }
            else -> return together { super.onTextContextMenuItem(id) }
        }
        return true
    }
    private fun plainText(slice: Slice): String {
        fun text(node: Node): String = node.text ?: when (node.type.name) {
            "hardBreak" -> "\n"
            "tableRow" -> node.content.children.joinToString("\t") { text(it).replace('\n', ' ') }
            else -> node.content.children.joinToString(if (node.isTextblock) "" else "\n", transform = ::text)
        }
        val nodes = slice.content.children
        return nodes.joinToString(if (nodes.firstOrNull()?.isInline == true) "" else "\n", transform = ::text)
    }

    // Checkboxes and section arrows

    private var pressed: Block? = null
    private fun markerAt(event: MotionEvent): Block? {
        val layout = layout ?: return null
        val line = layout.getLineForVertical(event.y.toInt())
        val block = projection.blocks[projection.indexAtText(layout.getLineStart(line))]
        val indent = block.style.indent * resources.displayMetrics.density
        val isToggle = block.style.marker is Marker.Task || block.style.marker is Marker.Section
        // The whole space in front of the text, which is wider than the box.
        return block.takeIf { isToggle && event.x < indent && layout.getLineStart(line) == block.start && event.y < layout.getLineBottom(line) }
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) pressed = markerAt(event)
        val block = pressed ?: return super.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP) {
            pressed = null
            if (markerAt(event) === block) toggle(block)
        }
        if (event.actionMasked == MotionEvent.ACTION_CANCEL) pressed = null
        return true
    }
    fun toggle(block: Block) {
        val at = base + block.markerPos
        host.perform {
            when (val marker = block.style.marker) {
                is Marker.Task -> setAttributes(at, mapOf("checked" to JsonPrimitive(!marker.done), "doing" to JsonPrimitive(false)))
                is Marker.Section -> setAttributes(at, mapOf("collapsed" to JsonPrimitive(marker.open)))
                else -> false
            }
        }
    }
    override fun performAccessibilityAction(action: Int, arguments: Bundle?) = together { super.performAccessibilityAction(action, arguments) }

    companion object {
        const val SLICE = "local.stash.slice"
    }
}
