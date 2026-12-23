package local.stash.editor

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Rect
import android.os.Bundle
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeProvider
import android.view.inputmethod.InputMethodManager
import android.widget.HorizontalScrollView
import local.stash.document.EditorKey
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.Selection
import local.stash.document.TableMap
import local.stash.document.Transaction
import local.stash.document.isHeaderCell
import local.stash.document.isTable

/** The text of a note with its tables placed over it. It grows with the note and sits in a scroll view. */
@SuppressLint("ViewConstructor")
class NoteView(context: Context, val editor: NoteEditor, val look: NoteLook = NoteLook(context)) : ViewGroup(context) {
    var onUpdate: (() -> Unit)? = null
    private var isEditing = false
    private val tables = ArrayList<TableHolder>()
    private var measuredWidthForTables = 0
    val text: NoteEditText
    private val outline = Outline(context, this)

    init {
        val projection = Projection(editor.state.doc)
        for (block in projection.blocks) if (block.node.isTable) tables += TableHolder(context, this).also { it.show(block.node, block.docStart) }
        text = NoteEditText(context, this, editor.state.doc, 0)
        addView(text)
        tables.forEach(::addView)
        editor.onChange = { showNote() }
        addView(outline)
    }
    fun tableHeight(block: Block): Int = tables.firstOrNull { it.table.node === block.node }?.measuredHeight ?: 0

    // Edits

    fun perform(command: Transaction.() -> Boolean) {
        home()?.finishComposing()
        editor.perform(command = command)
    }
    fun key(key: EditorKey) {
        home()?.finishComposing()
        editor.key(key)
    }
    fun undo() {
        home()?.finishComposing()
        editor.undo()
    }
    fun redo() {
        home()?.finishComposing()
        editor.redo()
    }
    /** Changes the note without showing it yet. */
    fun quietly(edit: () -> Unit) {
        val update = editor.onChange
        editor.onChange = null
        try {
            edit()
        } finally {
            editor.onChange = update
        }
    }
    fun changed() {
        onUpdate?.invoke()
    }

    // Showing the note

    private fun showNote() {
        show(null, null)
        showSelection()
        changed()
    }
    /** Shows the note. [source] is where the keyboard changed the text already. Returns whether that text had to change. */
    fun show(source: NoteEditText?, touched: IntRange2?): Boolean {
        val doc = editor.state.doc
        if (doc === text.projection.container && touched == null) return false
        isEditing = hasFocus()
        val blocks = Projection(doc).blocks.filter { it.node.isTable }
        // Untouched tables keep their view. The rest pair up in order when none was added or removed.
        val free = tables.toMutableList()
        val holders = blocks.map { block -> free.firstOrNull { it.table.node === block.node }?.also { free.remove(it) } }.toMutableList()
        if (free.size == holders.count { it == null }) for (index in holders.indices) if (holders[index] == null) holders[index] = free.removeAt(0)
        free.forEach(::removeView)
        tables.clear()
        var rewritten = false
        for ((block, held) in blocks.zip(holders)) {
            val holder = held ?: TableHolder(context, this).also { addView(it, childCount - 1) }
            if (holder.show(block.node, block.docStart, source, touched)) rewritten = true
            tables += holder
        }
        measureTables()
        val main = text.show(doc, 0, touched.takeIf { source === text })
        requestLayout()
        return if (source === text) main else rewritten
    }
    fun showSelection() {
        val selection = editor.state.selection
        val target = home() ?: return
        target.showSelection(selection)
        // Rebuilding a table drops the cell that had the focus.
        if ((hasFocus() || isEditing) && !target.isFocused) {
            target.requestFocus()
            context.getSystemService(InputMethodManager::class.java).showSoftInput(target, 0)
        }
    }
    /** The text that holds the selection: the note's or a cell's. */
    fun home(): NoteEditText? {
        val range = editor.state.selection.let { if (it.kind == Selection.Kind.CELLS) return cellAt(it.headCell!!) else it.wholeTables }
        for (holder in tables) for (cell in holder.table.cells) {
            if (range.from >= cell.base && range.to <= cell.base + cell.projection.container.content.size) return cell
        }
        return text
    }
    private fun cellAt(pos: Int) = tables.firstNotNullOfOrNull { holder -> holder.table.cells.firstOrNull { it.base == pos + 1 } }
    fun problem(): String? = text.problem() ?: tables.firstNotNullOfOrNull { holder -> holder.table.cells.firstNotNullOfOrNull { it.problem() } }

    // Layout

    private fun measureTables() {
        if (measuredWidthForTables > 0) {
            for (table in tables) table.measure(MeasureSpec.makeMeasureSpec(measuredWidthForTables, MeasureSpec.EXACTLY), MeasureSpec.UNSPECIFIED)
        }
    }
    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val width = MeasureSpec.getSize(widthSpec)
        measuredWidthForTables = width
        measureTables()
        text.fitTables()
        text.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.UNSPECIFIED)
        setMeasuredDimension(width, maxOf(text.measuredHeight, if (MeasureSpec.getMode(heightSpec) == MeasureSpec.EXACTLY) MeasureSpec.getSize(heightSpec) else 0))
    }
    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        text.layout(0, 0, r - l, maxOf(text.measuredHeight, b - t))
        outline.layout(0, 0, r - l, b - t)
        val layout = text.layout ?: return
        val blocks = text.projection.blocks.filter { it.node.isTable }
        for ((block, table) in blocks.zip(tables)) {
            val top = layout.getLineTop(layout.getLineForOffset(block.start))
            table.layout(0, top, r - l, top + table.measuredHeight)
        }
    }
}

/** Scrolls one table sideways. */
@SuppressLint("ViewConstructor")
class TableHolder(context: Context, host: NoteView) : HorizontalScrollView(context) {
    val table = TableGrid(context, host)
    init {
        addView(table)
        isHorizontalScrollBarEnabled = false
    }
    fun show(node: Node, pos: Int, source: NoteEditText? = null, touched: IntRange2? = null) = table.show(node, pos, source, touched)
    override fun onInterceptTouchEvent(event: MotionEvent) = table.width > width && super.onInterceptTouchEvent(event)
}

@SuppressLint("ViewConstructor")
class TableGrid(context: Context, private val host: NoteView) : ViewGroup(context) {
    private val density = resources.displayMetrics.density
    private val padding = (9 * density).toInt()
    private var map: TableMap? = null
    private var positions = emptyList<Int>()
    private var rowTops = IntArray(0)
    private val paint = Paint().apply { color = host.look.line; strokeWidth = density }
    lateinit var node: Node
        private set
    val cells = ArrayList<NoteEditText>()

    init {
        setWillNotDraw(false)
    }
    /** Returns whether the text of [source] had to change. */
    fun show(table: Node, pos: Int, source: NoteEditText?, touched: IntRange2?): Boolean {
        val next = if (::node.isInitialized && table === node) map!! else TableMap(table)
        val nextPositions = next.cells.distinct()
        val shape = { map: TableMap?, places: List<Int> -> map?.let { m -> listOf(m.width, m.height) + m.cells.map(places::indexOf) } }
        val headers = { value: Node, places: List<Int> -> places.map { place -> cell(value, place).isHeaderCell } }
        val isSame = ::node.isInitialized && (table === node ||
            shape(map, positions) == shape(next, nextPositions) && headers(node, positions) == headers(table, nextPositions))
        node = table
        map = next
        positions = nextPositions
        var rewritten = false
        if (isSame) {
            for ((cell, place) in cells.zip(positions)) {
                if (cell.show(cell(table, place), pos + place + 2, touched.takeIf { cell === source })) rewritten = true
            }
            return rewritten
        }
        removeAllViews()
        cells.clear()
        for (place in positions) {
            val node = cell(table, place)
            val cell = NoteEditText(context, host, node, pos + place + 2, node.isHeaderCell)
            val square = next.cells.indexOf(place)
            cell.contentDescription = "Row ${square / next.width + 1}, column ${square % next.width + 1}"
            cells += cell
            addView(cell)
        }
        return true
    }
    private fun cell(table: Node, place: Int) = table.nodeAt(place)!!

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val map = map ?: return setMeasuredDimension(0, 0)
        val column = (130 * density).toInt()
        val heights = IntArray(map.height)
        for ((cell, place) in cells.zip(positions)) {
            val rect = rect(map, place)
            cell.measure(MeasureSpec.makeMeasureSpec(rect.width() * column - 2 * padding, MeasureSpec.EXACTLY), MeasureSpec.UNSPECIFIED)
            // A merged cell only needs its rows to be high enough together.
            heights[rect.bottom - 1] = maxOf(heights[rect.bottom - 1], cell.measuredHeight + 2 * padding - (rect.top until rect.bottom - 1).sumOf { heights[it] })
        }
        rowTops = heights.runningFold(0, Int::plus).toIntArray()
        setMeasuredDimension(map.width * column + 1, rowTops.last() + 1)
    }
    private fun rect(map: TableMap, place: Int): Rect {
        val squares = map.cells.indices.filter { map.cells[it] == place }
        return Rect(squares.first() % map.width, squares.first() / map.width, squares.last() % map.width + 1, squares.last() / map.width + 1)
    }
    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        val map = map ?: return
        val column = (130 * density).toInt()
        for ((cell, place) in cells.zip(positions)) {
            val rect = rect(map, place)
            cell.layout(rect.left * column + padding, rowTops[rect.top] + padding, rect.right * column - padding, rowTops[rect.bottom] - padding)
        }
    }
    override fun onDraw(canvas: Canvas) {
        val map = map ?: return
        val column = 130 * density
        paint.style = Paint.Style.STROKE
        for (place in positions) {
            val rect = rect(map, place)
            canvas.drawRect((rect.left * column.toInt()).toFloat(), rowTops[rect.top].toFloat(), (rect.right * column.toInt()).toFloat(), rowTops[rect.bottom].toFloat(), paint)
        }
    }
}

/**
 * Headings and checkboxes are only drawn, so TalkBack finds them in this layer over the text.
 */
@SuppressLint("ViewConstructor")
class Outline(context: Context, private val host: NoteView) : View(context) {
    private val text get() = host.text

    init {
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
    }
    private val items get() = text.projection.blocks.withIndex().filter { (_, block) -> block.style.level > 0 || block.style.marker is Marker.Task }
    private fun bounds(block: Block): Rect? {
        val layout = text.layout ?: return null
        return Rect(0, layout.getLineTop(layout.getLineForOffset(block.start)), width, layout.getLineBottom(layout.getLineForOffset(block.end)))
    }
    private val provider = object : AccessibilityNodeProvider() {
        override fun createAccessibilityNodeInfo(id: Int): AccessibilityNodeInfo? {
            if (id == HOST_VIEW_ID) {
                val info = AccessibilityNodeInfo(this@Outline)
                this@Outline.onInitializeAccessibilityNodeInfo(info)
                val visible = Rect()
                getLocalVisibleRect(visible)
                for ((index, block) in items) if (bounds(block)?.let { Rect.intersects(it, visible) } == true) info.addChild(this@Outline, index)
                return info
            }
            val block = text.projection.blocks.getOrNull(id) ?: return null
            val info = AccessibilityNodeInfo(this@Outline, id)
            info.setParent(this@Outline)
            info.packageName = context.packageName
            info.text = block.text
            info.isVisibleToUser = true
            info.isEnabled = true
            info.isImportantForAccessibility = true
            val bounds = bounds(block) ?: return null
            val at = IntArray(2)
            getLocationOnScreen(at)
            bounds.offset(at[0], at[1])
            info.setBoundsInScreen(bounds)
            info.isHeading = block.style.level > 0
            val marker = block.style.marker
            info.className = if (marker is Marker.Task) "android.widget.CheckBox" else "android.widget.TextView"
            if (marker is Marker.Task) {
                info.isCheckable = true
                @Suppress("DEPRECATION")
                info.isChecked = marker.done
                info.addAction(AccessibilityNodeInfo.AccessibilityAction.ACTION_CLICK)
            }
            info.addAction(
                if (focusedItem == id) AccessibilityNodeInfo.AccessibilityAction.ACTION_CLEAR_ACCESSIBILITY_FOCUS
                else AccessibilityNodeInfo.AccessibilityAction.ACTION_ACCESSIBILITY_FOCUS,
            )
            info.isAccessibilityFocused = focusedItem == id
            return info
        }
        override fun performAction(id: Int, action: Int, arguments: Bundle?): Boolean {
            if (id == HOST_VIEW_ID) return this@Outline.performAccessibilityAction(action, arguments)
            when (action) {
                AccessibilityNodeInfo.ACTION_CLICK -> {
                    text.toggle(text.projection.blocks[id])
                    send(id, AccessibilityEvent.TYPE_WINDOW_CONTENT_CHANGED)
                }
                AccessibilityNodeInfo.ACTION_ACCESSIBILITY_FOCUS -> {
                    focusedItem = id
                    send(id, AccessibilityEvent.TYPE_VIEW_ACCESSIBILITY_FOCUSED)
                }
                AccessibilityNodeInfo.ACTION_CLEAR_ACCESSIBILITY_FOCUS -> focusedItem = -1
                else -> return false
            }
            return true
        }
    }
    private var focusedItem = -1
    @Suppress("DEPRECATION")
    private fun send(id: Int, type: Int) {
        val event = AccessibilityEvent.obtain(type)
        event.setSource(this, id)
        event.packageName = context.packageName
        parent?.requestSendAccessibilityEvent(this, event)
    }
    override fun getAccessibilityNodeProvider(): AccessibilityNodeProvider = provider
}
