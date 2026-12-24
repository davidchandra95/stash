package local.stash.editor

import android.annotation.SuppressLint
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.PointF
import android.graphics.Rect
import android.graphics.RectF
import android.os.Bundle
import android.os.PersistableBundle
import android.text.Editable
import android.text.InputType
import android.text.Spannable
import android.text.Spanned
import android.text.TextWatcher
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.ViewConfiguration
import android.view.WindowInsets
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputConnectionWrapper
import android.view.inputmethod.TextAttribute
import android.widget.EditText
import java.util.UUID
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import local.stash.document.EditorKey
import local.stash.document.Node
import local.stash.document.Selection
import local.stash.document.Slice
import local.stash.document.copySlice
import local.stash.document.insertLinkedText
import local.stash.document.insertNoteLink
import local.stash.document.insertPlainText
import local.stash.document.isTable
import local.stash.document.linkSelection
import local.stash.document.noteInLink
import local.stash.document.taskInLink
import local.stash.document.insertTaskLink
import local.stash.document.paste
import local.stash.document.htmlSlice
import local.stash.document.pasteSpreadsheet
import local.stash.document.extendCells
import local.stash.document.leaveCell
import local.stash.document.clearCells
import local.stash.document.press
import local.stash.document.setAttributes
import local.stash.document.toggleSection

/**
 * The keyboard edits the text of a plain [EditText]. Each finished edit is repeated on the
 * note, and whatever the note then looks like is put back as the smallest change. Ordinary typing changes
 * nothing back, so the keyboard never loses the word it is composing.
 */
@SuppressLint("ViewConstructor", "AppCompatCustomView")
class NoteEditText(context: Context, val host: NoteView, container: Node, var base: Int, private val header: Boolean? = null) : EditText(context) {
    private val editor get() = host.editor
    // A synced table cell can itself contain a table. Its grid lays these over the reserved lines.
    internal val nested = mutableListOf<TableHolder>()
    private fun tableHeight(block: Block): Int = if (header == null) host.tableHeight(block)
        else nested.firstOrNull { it.table.node === block.node }?.measuredHeight ?: 0
    var projection = host.projection(container, header)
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
        updateBottomMargin()
        includeFontPadding = false
        textSize = if (header == null) 17f else 15.5f
        setTextColor(host.look.ink)
        // Let Android handle blinking, positioning and selection handles. Its default drawable
        // fills the entire line, including paragraph spacing and any large inline images.
        textCursorDrawable = object : android.graphics.drawable.ColorDrawable(host.look.accent) {
            override fun getIntrinsicWidth() = maxOf(2, (2 * host.look.density).toInt())
            override fun draw(canvas: Canvas) {
                val layout = this@NoteEditText.layout ?: return
                val line = layout.getLineForVertical(bounds.top)
                val block = projection.blocks[projection.indexAtText(layout.getLineStart(line))]
                val size = block.style.size * host.look.textScale
                // Anchor the short caret to the same edge Android uses for the handle.
                val bottom = bounds.bottom.toFloat()
                canvas.save()
                canvas.clipRect(bounds.left.toFloat(), bottom - size * 1.12f, bounds.right.toFloat(), bottom)
                super.draw(canvas)
                canvas.restore()
            }
        }
        highlightColor = (host.look.accent and 0x00FFFFFF) or 0x47000000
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
        // Pictures from the keyboard, or dropped here.
        setOnReceiveContentListener(arrayOf("image/*")) { _, content ->
            val pictures = (0 until content.clip.itemCount).mapNotNull { content.clip.getItemAt(it).uri }
            if (pictures.isEmpty()) return@setOnReceiveContentListener content
            host.actions.addPictures(pictures, content)
            null
        }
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
        if (container === projection.container && touched == null && projection.preview == host.previewHidden &&
            (header != null || projection.folded == editor.folds.positions)) return false
        val next = host.projection(container, header)
        val update = update(projection, next, touched)
        val folding = projection.folded.size != next.folded.size || projection.preview != next.preview ||
            projection.blocks.size != next.blocks.size && (update.first until update.last).any { next.blocks[it].style.sectionTop }
        projection = next
        updateBottomMargin()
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
        if (rewritten && folding) {
            // NoteText skips notifications for moved spans while typing. After a fold, Android
            // can reuse a cached drawing of the old lines. Refresh the affected tail together.
            val refresh = object : android.text.style.UpdateLayout {}
            text.setSpan(refresh, update.from, text.length, Spanned.SPAN_INCLUSIVE_INCLUSIVE)
            text.removeSpan(refresh)
        }
        endBatchEdit()
        applying = false
        // The keyboard is not told to start over. That loses keys that were pressed quickly, and stops a held Backspace.
        return rewritten
    }

    // The last block has no next line to carry its margin. Keep it outside the text layout.
    private fun updateBottomMargin() {
        val margin = (projection.blocks.last().style.after * host.look.density).toInt()
        if (!ready || paddingBottom != margin) setPadding(0, 0, 0, margin)
    }

    private fun spans(block: Block): List<Placed> = buildList {
        val last = block === projection.blocks.last()
        val flags = if (last) Spanned.SPAN_INCLUSIVE_INCLUSIVE else Spanned.SPAN_INCLUSIVE_EXCLUSIVE
        add(Placed(BlockSpan(block.style, host.look), block.start, block.end + if (last) 0 else 1, flags))
        if (block.node.isTable) add(Placed(TableSpan(tableHeight(block)), block.start, block.end))
        else if (!block.isText) add(Placed(LeafSpan(block.node.type.name), block.start, block.end))
        for (run in block.runs) {
            if (run.marks.isNotEmpty()) add(Placed(MarkSpan(run.marks, host.look), block.start + run.from, block.start + run.to))
            if (run.leaf != null) add(Placed(leaf(run.leaf, block.style.indent), block.start + run.from, block.start + run.to))
        }
    }
    private fun leaf(node: Node, indent: Int): Any = when (node.type.name) {
        "image" -> PictureSpan.of(node, indent, this) ?: LeafSpan("${node.string("alt").orEmpty().ifEmpty { "Picture" }} can’t be shown")
        "noteReference" -> ReferenceSpan(node.string("noteId")?.let(host.actions::title) ?: node.string("fallbackTitle").orEmpty().ifEmpty { "Untitled" }, indent, this)
        "taskReference" -> ReferenceSpan(node.string("taskId")?.let(host.actions::taskTitle) ?: node.string("fallbackTitle").orEmpty().ifEmpty { "Task" }, indent, this)
        else -> LeafSpan(node.type.name)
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
    internal var highlights: FindHighlights? = null
        set(value) {
            field = value
            invalidate()
        }

    override fun onDraw(canvas: Canvas) {
        drawBackgrounds(canvas)
        highlights?.draw(canvas, layout, clip, this)
        super.onDraw(canvas)
        frame?.let { drawFrame(canvas, it) }
    }
    private fun drawBackgrounds(canvas: Canvas) {
        val layout = layout ?: return
        val text = text
        if (!canvas.getClipBounds(clip)) return
        val from = layout.getLineStart(layout.getLineForVertical(clip.top))
        val to = layout.getLineEnd(layout.getLineForVertical(clip.bottom))
        // Draw code and section panels first, behind both formatting and Find.
        for (block in text.getSpans(from, to, BlockSpan::class.java)) {
            val panel = block.style.panel ?: continue
            val start = text.getSpanStart(block)
            val end = text.getSpanEnd(block)
            val section = block.style.sectionTop || block.style.sectionBottom || block.style.kind != "codeBlock"
            val inset = (10 * density).toInt()
            val top = layout.getLineTop(layout.getLineForOffset(start)) + when {
                block.style.sectionTop -> block.before - inset
                section -> 0
                else -> block.before
            }
            val lineBottom = layout.getLineBottom(layout.getLineForOffset(maxOf(start, end - 1)))
            val bottom = lineBottom + if (block.style.sectionBottom) inset else 0
            val radius = 14 * density
            fill.color = host.look.fill
            canvas.save()
            canvas.clipRect(0, top, width, bottom)
            canvas.drawRoundRect(panel * density, if (section && !block.style.sectionTop) top - radius else top.toFloat(),
                width.toFloat(), if (section && !block.style.sectionBottom) bottom + radius else bottom.toFloat(),
                radius, radius, fill)
            canvas.restore()
        }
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
                val style = projection.blocks[projection.indexAtText(lineStart)].style
                val top = maxOf(layout.getLineTop(line).toFloat(), layout.getLineBaseline(line) - style.size * host.look.textScale)
                canvas.drawRect(minOf(left, right), top, maxOf(left, right), layout.getLineBottom(line).toFloat(), fill)
            }
        }
    }

    /** Makes room for tables that changed their height. */
    fun fitTables() {
        val text = text
        for (block in projection.blocks) {
            if (!block.node.isTable) continue
            val wanted = TableSpan(tableHeight(block))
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
        if (host.text.projection.folded != editor.folds.positions) {
            post { host.show(null, null); host.showSelection(); host.changed() }
            return
        }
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

    override fun onKeyPreIme(keyCode: Int, event: KeyEvent): Boolean {
        // Gboard can reopen on Tab before a table gets the key. If the user
        // closed it, let the editor move cells without waking the keyboard.
        if (header != null && keyCode == KeyEvent.KEYCODE_TAB &&
            (event.hasNoModifiers() || event.hasModifiers(KeyEvent.META_SHIFT_ON)) &&
            rootWindowInsets?.isVisible(WindowInsets.Type.ime()) == false) {
            if (event.action == KeyEvent.ACTION_DOWN) onKeyDown(keyCode, event)
            return true
        }
        return super.onKeyPreIme(keyCode, event)
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        if (header != null && (event.hasNoModifiers() || event.hasModifiers(KeyEvent.META_SHIFT_ON))) {
            val vertical = keyCode == KeyEvent.KEYCODE_DPAD_UP || keyCode == KeyEvent.KEYCODE_DPAD_DOWN
            val direction = when (keyCode) {
                KeyEvent.KEYCODE_DPAD_UP, KeyEvent.KEYCODE_DPAD_LEFT -> -1
                KeyEvent.KEYCODE_DPAD_DOWN, KeyEvent.KEYCODE_DPAD_RIGHT -> 1
                else -> 0
            }
            if (direction != 0 && (editor.state.selection.kind == Selection.Kind.CELLS ||
                    selectionStart == selectionEnd && selectionStart == (if (direction < 0) 0 else text.length))) {
                host.perform { if (event.isShiftPressed) extendCells(vertical, direction) else leaveCell(vertical, direction) }
                return true
            }
        }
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

    override fun onTextContextMenuItem(action: Int): Boolean {
        val clipboard = context.getSystemService(ClipboardManager::class.java)
        when (action) {
            android.R.id.undo -> host.undo()
            android.R.id.redo -> host.redo()
            android.R.id.copy, android.R.id.cut -> {
                val slice = editor.state.doc.copySlice(editor.state.selection)
                val clip = ClipData("Note", arrayOf(ClipDescription.MIMETYPE_TEXT_PLAIN), ClipData.Item(plainText(slice)))
                val json = slice.json.toString()
                val id = UUID.randomUUID().toString()
                copied = Copied(id, slice)
                clip.description.extras = PersistableBundle().apply {
                    putString(COPY, id)
                    // Larger ones, such as pictures, do not fit through the clipboard. They only paste while the app runs.
                    if (json.length < 200_000) putString(SLICE, json)
                }
                clipboard.setPrimaryClip(clip)
                if (action == android.R.id.cut) host.key(EditorKey.BACKSPACE)
                else if (editor.state.selection.kind != Selection.Kind.CELLS) setSelection(selectionEnd)
            }
            android.R.id.paste, android.R.id.pasteAsPlainText -> {
                val clip = clipboard.primaryClip ?: return true
                val isPlain = action == android.R.id.pasteAsPlainText
                val extras = clip.description.extras.takeIf { !isPlain }
                val slice = copied?.takeIf { it.id == extras?.getString(COPY) }?.slice ?: extras?.getString(SLICE)?.let {
                    try { Slice.read(Json.parseToJsonElement(it)) } catch (_: Exception) { null }
                }
                val pictures = (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
                if (slice == null && !isPlain && pictures.isNotEmpty() && clip.description.hasMimeType("image/*")) {
                    host.actions.addPictures(pictures, clip)
                    return true
                }
                editor.closeUndoGroup()
                val item = clip.getItemAt(0)
                val text = item.coerceToText(context) ?: ""
                val rich = !isPlain && editor.state.selection.start.parent.type.name != "codeBlock"
                val pasted = try {
                    val html = if (rich && slice == null) item.htmlText ?: (text as? Spanned)?.let {
                        android.text.Html.toHtml(it, android.text.Html.TO_HTML_PARAGRAPH_LINES_INDIVIDUAL)
                    } else null
                    val data = slice ?: html?.let(::htmlSlice)
                    if (data != null) host.perform { paste(data) }
                    data != null
                } catch (_: Exception) {
                    // Other apps can supply incomplete or unsupported markup. Keep the plain text.
                    false
                }
                if (!pasted) pasteText(text.toString(), isPlain, clip.description.hasMimeType("text/tab-separated-values"))
                editor.closeUndoGroup()
            }
            else -> return together { super.onTextContextMenuItem(action) }
        }
        return true
    }
    private fun pasteText(text: String, isPlain: Boolean, tabular: Boolean) {
        if (text.isEmpty()) return
        val note = if (isPlain) null else noteInLink(text.trim())
        val title = note?.let(host.actions::title)
        val task = if (isPlain) null else taskInLink(text.trim())
        val taskTitle = task?.let(host.actions::taskTitle)
        host.perform {
            if (!isPlain && pasteSpreadsheet(text, tabular)) return@perform true
            if (selection.kind == Selection.Kind.CELLS) clearCells()
            if (!isPlain && note == null && task == null && linkSelection(text)) return@perform true
            if (!selection.isEmpty) press(EditorKey.BACKSPACE)
            when {
                taskTitle != null && insertTaskLink(task, taskTitle) -> true
                title != null && insertNoteLink(note, title, selection.from, selection.from) -> true
                isPlain -> insertPlainText(text)
                else -> insertLinkedText(text)
            }
        }
    }
    private fun plainText(slice: Slice): String {
        fun text(node: Node): String = node.text ?: when (node.type.name) {
            "hardBreak" -> "\n"
            "noteReference", "taskReference" -> node.string("fallbackTitle").orEmpty()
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
        val indent = BlockSpan(block.style, host.look).getLeadingMargin(true)
        val isToggle = when (val marker = block.style.marker) {
            is Marker.Heading -> marker.canFold || marker.number != null
            is Marker.Label, is Marker.Task, is Marker.Section -> true
            else -> false
        }
        // The whole space in front of the text, which is wider than the box.
        return block.takeIf { isToggle && event.x < indent && layout.getLineStart(line) == block.start && event.y < layout.getLineBottom(line) }
    }
    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) pressed = markerAt(event)
        val block = pressed ?: return touchFrame(event) || touchItem(event) || super.onTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP) {
            pressed = null
            if (markerAt(event) === block) {
                val heading = block.style.marker as? Marker.Heading
                if (block.style.marker is Marker.Label || heading?.number != null && event.x >= 32 * density) {
                    host.actions.numbering(base + block.markerPos)
                } else toggle(block)
            }
        }
        if (event.actionMasked == MotionEvent.ACTION_CANCEL) pressed = null
        return true
    }
    fun toggle(block: Block) {
        val at = base + block.markerPos
        if (block.style.marker is Marker.Heading) {
            finishComposing()
            editor.toggleFold(at)
            return
        }
        if (block.style.marker is Marker.Section) editor.closeUndoGroup()
        host.perform {
            when (val marker = block.style.marker) {
                is Marker.Task -> setAttributes(at, mapOf("checked" to JsonPrimitive(!marker.done), "doing" to JsonPrimitive(false)))
                is Marker.Section -> toggleSection(at)
                else -> false
            }
        }
    }

    // Links and pictures

    /** How wide a line can be. */
    internal var room = 0
        private set
    override fun onMeasure(widthMeasureSpec: Int, heightMeasureSpec: Int) {
        room = MeasureSpec.getSize(widthMeasureSpec)
        super.onMeasure(widthMeasureSpec, heightMeasureSpec)
    }
    /** Shows a picture again after it loaded or changed its size. Android keeps what it drew before. */
    internal fun redraw(span: PictureSpan) {
        val text = text
        val from = text.getSpanStart(span)
        if (from < 0) return
        // Setting the same span at the same offsets can leave the cached placeholder on screen.
        val to = text.getSpanEnd(span)
        val flags = text.getSpanFlags(span)
        val wasApplying = applying
        applying = true
        try {
            text.removeSpan(span)
            text.setSpan(span, from, to, flags)
        } finally {
            applying = wasApplying
        }
    }

    private var tapped: Any? = null
    private var tappedAt = 0
    override fun performLongClick(): Boolean {
        if (tapped is NoteLink.Note || tapped is NoteLink.Task) {
            val pos = base + projection.doc(tappedAt)
            if (editor.state.doc.nodeAt(pos)?.type?.name in setOf("noteReference", "taskReference")) {
                tapped = null
                host.actions.reference(pos)
                return true
            }
        }
        return super.performLongClick()
    }
    /** Opens a link or selects a picture. */
    private fun touchItem(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            tapped = null
            val at = characterAt(event.x, event.y) ?: return false
            tappedAt = at
            tapped = itemAt(at)
        }
        if (event.actionMasked == MotionEvent.ACTION_CANCEL) tapped = null
        val item = tapped ?: return false
        if (event.actionMasked != MotionEvent.ACTION_UP) return false
        tapped = null
        if (event.eventTime - event.downTime >= ViewConfiguration.getLongPressTimeout()) return false
        if (characterAt(event.x, event.y)?.let(::itemAt) != item) return false
        // The text must not take this as a tap for the caret.
        val cancel = MotionEvent.obtain(event).apply { action = MotionEvent.ACTION_CANCEL }
        super.onTouchEvent(cancel)
        cancel.recycle()
        if (item is NoteLink) host.actions.open(item) else selectPicture(tappedAt)
        return true
    }
    private fun itemAt(at: Int): Any? {
        val text = text
        text.getSpans(at, at + 1, PictureSpan::class.java).firstOrNull()?.let { return it }
        val node = editor.state.doc.nodeAt(base + projection.doc(at)) ?: return null
        return when (node.type.name) {
            "noteReference" -> NoteLink.Note(node.string("noteId").orEmpty())
            "taskReference" -> NoteLink.Task(node.string("taskId").orEmpty())
            // While writing, a tap puts the caret in the words of a link.
            else -> node.marks.firstOrNull { it.type.name == "link" && !isFocused }?.attrs?.get("href")?.let { (it as? JsonPrimitive)?.contentOrNull }?.let { href ->
                noteInLink(href)?.let(NoteLink::Note) ?: NoteLink.Address(href)
            }
        }
    }
    /** The character drawn at a point. */
    private fun characterAt(x: Float, y: Float): Int? {
        val layout = layout ?: return null
        val line = layout.getLineForVertical(y.toInt())
        if (y > layout.getLineBottom(line) || x < layout.getLineLeft(line) || x > layout.getLineRight(line)) return null
        val near = layout.getOffsetForHorizontal(line, x)
        val end = layout.getLineEnd(line)
        return (maxOf(layout.getLineStart(line), near - 1)..minOf(near, end - 1)).firstOrNull { at ->
            val from = layout.getPrimaryHorizontal(at)
            val to = if (at + 1 < end) layout.getPrimaryHorizontal(at + 1) else layout.getLineRight(line)
            x in minOf(from, to)..maxOf(from, to)
        }
    }
    private fun selectPicture(at: Int) {
        requestFocus()
        finishComposing()
        editor.select(Selection.node(editor.state.doc, base + projection.doc(at)))
        invalidate()
    }

    /** The outline of a selected picture, with a button to remove it and a corner to change its size. */
    private class Frame(val span: PictureSpan, val at: Int, val rect: RectF)
    private val frame: Frame? get() {
        val layout = layout ?: return null
        if (!isFocused || selectionEnd != selectionStart + 1) return null
        val at = selectionStart
        val span = text.getSpans(at, at + 1, PictureSpan::class.java).firstOrNull() ?: return null
        val line = layout.getLineForOffset(at)
        val left = layout.getPrimaryHorizontal(at)
        val bottom = layout.getLineBaseline(line).toFloat()
        return Frame(span, at, RectF(left, bottom - span.height, left + span.width, bottom))
    }
    private val density = resources.displayMetrics.density
    private fun Frame.removal() = PointF(rect.right - 20 * density, rect.top + 20 * density)
    private fun PointF.isNear(event: MotionEvent) = maxOf(abs(event.x - x), abs(event.y - y)) <= 24 * density
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG)
    private fun drawFrame(canvas: Canvas, frame: Frame) {
        val radius = PictureSpan.RADIUS * density
        stroke.style = Paint.Style.STROKE
        stroke.strokeWidth = 2.5f * density
        stroke.color = host.look.accent
        canvas.drawRoundRect(frame.rect, radius, radius, stroke)
        fun dot(x: Float, y: Float, size: Float, color: Int) {
            stroke.style = Paint.Style.FILL
            stroke.color = color
            canvas.drawCircle(x, y, size * density, stroke)
        }
        dot(frame.rect.right - 3 * density, frame.rect.bottom - 3 * density, 9f, Color.WHITE)
        dot(frame.rect.right - 3 * density, frame.rect.bottom - 3 * density, 6.5f, host.look.accent)
        val remove = frame.removal()
        dot(remove.x, remove.y, 14f, 0xCC0C0C0D.toInt())
        stroke.color = Color.WHITE
        stroke.strokeWidth = 2 * density
        stroke.strokeCap = Paint.Cap.ROUND
        val arm = 4.5f * density
        canvas.drawLine(remove.x - arm, remove.y - arm, remove.x + arm, remove.y + arm, stroke)
        canvas.drawLine(remove.x - arm, remove.y + arm, remove.x + arm, remove.y - arm, stroke)
    }
    private class Resize(val span: PictureSpan, val at: Int, val startX: Float, val startY: Float, val startWidth: Int, var width: Float)
    private var resize: Resize? = null
    private var removing = false
    internal fun previewWidth(span: PictureSpan): Float? = resize?.takeIf { it.span === span }?.width
    private fun touchFrame(event: MotionEvent): Boolean {
        val resize = resize
        when (event.actionMasked) {
            MotionEvent.ACTION_DOWN -> {
                removing = false
                this.resize = null
                val frame = frame ?: return false
                if (PointF(frame.rect.right, frame.rect.bottom).isNear(event)) {
                    this.resize = Resize(frame.span, frame.at, event.rawX, event.rawY, frame.span.width, frame.span.width.toFloat())
                    parent.requestDisallowInterceptTouchEvent(true)
                } else if (frame.removal().isNear(event)) {
                    removing = true
                } else {
                    return false
                }
            }
            MotionEvent.ACTION_MOVE -> if (resize != null) {
                val x = event.rawX - resize.startX
                val y = (event.rawY - resize.startY) * resize.span.ratio
                // The direction that moved further decides.
                val width = (resize.startWidth + if (abs(x) >= abs(y)) x else y).coerceIn(resize.span.smallest, resize.span.limit)
                if (width != resize.width) {
                    resize.width = width
                    redraw(resize.span)
                }
            }
            MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                val isDone = event.actionMasked == MotionEvent.ACTION_UP
                val wasRemoving = removing
                removing = false
                this.resize = null
                if (resize != null) {
                    val width = (resize.width / density).roundToInt()
                    redraw(resize.span)
                    if (isDone && resize.width.roundToInt() != resize.startWidth) {
                        editor.closeUndoGroup()
                        host.perform {
                            setAttributes(
                                base + projection.doc(resize.at),
                                mapOf("width" to JsonPrimitive(width), "height" to JsonPrimitive((width / resize.span.ratio).roundToInt().coerceAtLeast(1))),
                            )
                        }
                        editor.closeUndoGroup()
                    }
                    return true
                }
                if (!wasRemoving) return false
                if (isDone && frame?.removal()?.isNear(event) == true) host.key(EditorKey.BACKSPACE)
                return true
            }
        }
        return this.resize != null || removing
    }
    override fun performAccessibilityAction(action: Int, arguments: Bundle?) = together { super.performAccessibilityAction(action, arguments) }

    companion object {
        const val SLICE = "local.stash.slice"
        private const val COPY = "local.stash.copy"
        private class Copied(val id: String, val slice: Slice)
        private var copied: Copied? = null
    }
}
