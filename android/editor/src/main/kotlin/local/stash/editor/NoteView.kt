package local.stash.editor

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.os.Bundle
import android.view.MotionEvent
import android.view.TouchDelegate
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityEvent
import android.view.accessibility.AccessibilityNodeInfo
import android.view.accessibility.AccessibilityNodeProvider
import android.widget.HorizontalScrollView
import local.stash.document.EditorKey
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.NoteImage
import local.stash.document.Selection
import local.stash.document.TableMap
import local.stash.document.Transaction
import local.stash.document.colspan
import local.stash.document.rowspan
import local.stash.document.columnWidths
import local.stash.document.selectCellsTo
import local.stash.document.insertImages
import local.stash.document.isHeaderCell
import local.stash.document.isTable

/** The text of a note with its tables placed over it. It grows with the note and sits in a scroll view. */
@SuppressLint("ViewConstructor")
class NoteView(
    context: Context, val editor: NoteEditor, val look: NoteLook = NoteLook(context), val actions: NoteActions = NoteActions.None,
) : ViewGroup(context) {
    var onUpdate: (() -> Unit)? = null
    // Find can look inside a closed section without changing its saved state.
    var previewHidden = false
        set(value) {
            if (field == value) return
            field = value
            // A user may have tapped into a normally closed body while Find was open.
            // Move back to its title before hiding the body again.
            if (!value) {
                val from = editor.state.selection.start
                for (depth in 2..from.depth) {
                    if (from.node(depth).type.name == "collapsibleBody" && from.node(depth - 1).isTrue("collapsed")) {
                        editor.select(Selection.near(editor.state.doc, from.before(depth), -1))
                        return
                    }
                }
            }
            showNote()
        }
    internal fun projection(node: Node, header: Boolean? = null) = Projection(
        node, header, if (header == null) editor.folds.positions else emptySet(), previewHidden,
    )
    private val tables = ArrayList<TableHolder>()
    private var measuredWidthForTables = 0
    val text: NoteEditText
    private val outline = Outline(context, this)

    init {
        val projection = projection(editor.state.doc)
        for (block in projection.blocks) if (block.node.isTable) tables += TableHolder(context, this).also { it.show(block.node, block.docStart) }
        text = NoteEditText(context, this, editor.state.doc, 0)
        addView(text)
        tables.forEach(::addView)
        editor.onChange = { showNote() }
        addView(outline)
    }
    fun tableHeight(block: Block): Int = tables.firstOrNull { it.table.node === block.node }?.measuredHeight ?: 0

    // Innermost cells first so a caret in a nested table reaches the right EditText.
    private fun allCells() = tables.asSequence().flatMap { it.table.allCells() }
    fun search() = NoteSearch(listOf(text) + allCells())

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
    /** Adds pictures at the caret, as one step for undo. Returns false inside code, where there can't be any. */
    fun insertPictures(pictures: List<NoteImage>): Boolean {
        home()?.finishComposing()
        editor.closeUndoGroup()
        return editor.perform { insertImages(pictures) }.also { editor.closeUndoGroup() }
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
        val selection = editor.state.selection.selectedCells.toSet()
        tables.forEach { it.table.refreshSelection(selection) }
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
        if (doc === text.projection.container && touched == null && text.projection.folded == editor.folds.positions &&
            text.projection.preview == previewHidden) return false
        val blocks = projection(doc).blocks.filter { it.node.isTable }
        // Untouched tables keep their view. The rest pair up in order when none was added or removed.
        val free = tables.toMutableList()
        val holders = blocks.map { block -> free.firstOrNull { it.table.node === block.node }?.also { free.remove(it) } }.toMutableList()
        if (free.size == holders.count { it == null }) for (index in holders.indices) if (holders[index] == null) holders[index] = free.removeAt(0)
        if (free.any { it.hasFocus() }) text.requestFocus()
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
        if (hasFocus() && !target.isFocused) target.requestFocus()
    }
    /** The text that holds the selection: the note's or a cell's. */
    fun home(): NoteEditText? {
        val range = editor.state.selection.let { if (it.kind == Selection.Kind.CELLS) return cellAt(it.headCell!!) else it.wholeTables }
        for (cell in allCells()) {
            if (range.from >= cell.base && range.to <= cell.base + cell.projection.container.content.size) return cell
        }
        return text
    }
    private fun cellAt(pos: Int) = allCells().firstOrNull { it.base == pos + 1 }
    fun problem(): String? = text.problem() ?: allCells().firstNotNullOfOrNull { it.problem() }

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
            val top = layout.getLineBaseline(layout.getLineForOffset(block.start)) - table.measuredHeight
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
    private var columnLefts = IntArray(0)
    private var rectangles = emptyList<TableMap.Rect>()
    private var backgrounds = emptyList<Int>()
    private var selected = emptySet<Int>()
    private val paint = Paint().apply { color = host.look.line; strokeWidth = density }
    lateinit var node: Node
        private set
    val cells = ArrayList<NoteEditText>()
    internal fun allCells(): Sequence<NoteEditText> = sequence {
        for (cell in cells) {
            for (child in cell.nested) yieldAll(child.table.allCells())
            yield(cell)
        }
    }

    init {
        setWillNotDraw(false)
    }
    /** Returns whether the text of [source] had to change. */
    fun show(table: Node, pos: Int, source: NoteEditText?, touched: IntRange2?): Boolean {
        val next = if (::node.isInitialized && table === node) map!! else TableMap(table)
        val nextPositions = next.cells.distinct()
        // Cache geometry for layout, drawing and hit testing. A merged cell occupies several squares.
        val boxes = if (::node.isInitialized && table === node) rectangles else {
            val first = mutableMapOf<Int, Int>()
            next.cells.forEachIndexed { index, place -> first.putIfAbsent(place, index) }
            nextPositions.map { place ->
                val index = first.getValue(place)
                val left = index % next.width
                val top = index / next.width
                val cell = cell(table, place)
                TableMap.Rect(left, top, left + cell.colspan, top + cell.rowspan)
            }
        }
        val isSame = ::node.isInitialized && (table === node || rectangles == boxes &&
            positions.indices.all { cell(node, positions[it]).isHeaderCell == cell(table, nextPositions[it]).isHeaderCell })
        if (!::node.isInitialized || table !== node) {
            backgrounds = nextPositions.map { tableColor(cell(table, it).string("backgroundColor")) }
            val widths = IntArray(next.width) { 130 }
            for ((index, box) in boxes.withIndex()) {
                if (box.top != 0) break
                val values = cell(table, nextPositions[index]).columnWidths ?: continue
                for (col in box.left until box.right) {
                    val width = values.getOrNull(col - box.left) ?: continue
                    if (width > 0) widths[col] = width.coerceIn(56, 2048)
                }
            }
            val edges = widths.runningFold(0) { left, width -> left + (width * density).toInt() }.toIntArray()
            if (!edges.contentEquals(columnLefts)) {
                columnLefts = edges
                requestLayout()
            }
            invalidate()
        }
        rectangles = boxes
        node = table
        map = next
        positions = nextPositions
        var rewritten = false
        if (isSame) {
            for ((cell, place) in cells.zip(positions)) {
                if (cell.show(cell(table, place), pos + place + 2, touched.takeIf { cell === source })) rewritten = true
                if (showNested(cell, source, touched)) rewritten = true
            }
            return rewritten
        }
        // Removing the focused cell closes the keyboard. Hand focus to the
        // note first, then showSelection moves it to the new cell.
        if (hasFocus()) host.text.requestFocus()
        removeAllViews()
        selected = emptySet()
        cells.clear()
        for (place in positions) {
            val node = cell(table, place)
            val cell = NoteEditText(context, host, node, pos + place + 2, node.isHeaderCell)
            val box = boxes[cells.size]
            cell.contentDescription = "Row ${box.top + 1}, column ${box.left + 1}"
            cells += cell
            addView(cell)
            showNested(cell, source, touched)
        }
        return true
    }
    private fun showNested(cell: NoteEditText, source: NoteEditText?, touched: IntRange2?): Boolean {
        var rewritten = false
        var index = 0
        for (block in cell.projection.blocks) {
            if (!block.node.isTable) continue
            val holder = cell.nested.getOrNull(index) ?: TableHolder(context, host).also {
                cell.nested += it
                addView(it)
            }
            if (holder.show(block.node, cell.base + block.docStart, source, touched)) rewritten = true
            index++
        }
        while (cell.nested.size > index) {
            val removed = cell.nested.removeAt(index)
            if (removed.hasFocus()) host.text.requestFocus()
            removeView(removed)
        }
        return rewritten
    }

    private fun cell(table: Node, place: Int) = table.nodeAt(place)!!

    override fun onMeasure(widthSpec: Int, heightSpec: Int) {
        val map = map ?: return setMeasuredDimension(0, 0)
        val heights = IntArray(map.height) { (44 * density).toInt() }
        for ((index, cell) in cells.withIndex()) {
            val rect = rectangles[index]
            val width = columnLefts[rect.right] - columnLefts[rect.left]
            val cellWidth = MeasureSpec.makeMeasureSpec(width - 2 * padding, MeasureSpec.EXACTLY)
            if (cell.nested.isNotEmpty()) {
                cell.nested.forEach { it.measure(cellWidth, MeasureSpec.UNSPECIFIED) }
                cell.fitTables()
            }
            cell.measure(cellWidth, MeasureSpec.UNSPECIFIED)
            val previous = (rect.top until rect.bottom - 1).sumOf { heights[it] }
            heights[rect.bottom - 1] = maxOf(heights[rect.bottom - 1], cell.measuredHeight + 2 * padding - previous)
        }
        rowTops = heights.runningFold(0, Int::plus).toIntArray()
        setMeasuredDimension(columnLefts.last(), rowTops.last())
    }
    override fun onLayout(changed: Boolean, l: Int, t: Int, r: Int, b: Int) {
        for ((index, cell) in cells.withIndex()) {
            val rect = rectangles[index]
            cell.layout(columnLefts[rect.left] + padding, rowTops[rect.top] + padding,
                columnLefts[rect.right] - padding, rowTops[rect.bottom] - padding)
            if (cell.nested.isNotEmpty()) {
                var child = 0
                for (block in cell.projection.blocks) {
                    if (!block.node.isTable) continue
                    val holder = cell.nested[child++]
                    val top = cell.top + cell.layout.getLineBaseline(cell.layout.getLineForOffset(block.start)) - holder.measuredHeight
                    holder.layout(cell.left, top, cell.right, top + holder.measuredHeight)
                }
            }
        }
    }

    fun refreshSelection(next: Set<Int>) {
        for (cell in cells) for (holder in cell.nested) holder.table.refreshSelection(next)
        if (selected != next) {
            selected = next
            for (cell in cells) {
                cell.isSelected = cell.base - 1 in selected
                cell.isCursorVisible = !cell.isSelected
                cell.highlightColor = if (cell.isSelected) Color.TRANSPARENT else (host.look.accent and 0xFFFFFF) or 0x47000000
            }
            invalidate()
        }
    }

    // A tap chooses the far corner. Let the parent scroll views intercept swipes as usual.
    override fun dispatchTouchEvent(event: MotionEvent): Boolean {
        if (selected.isEmpty() || cells.none { it.base - 1 in selected }) return super.dispatchTouchEvent(event)
        if (event.actionMasked == MotionEvent.ACTION_UP) {
            val cell = cells.firstOrNull {
                event.x >= it.left - padding && event.x < it.right + padding &&
                    event.y >= it.top - padding && event.y < it.bottom + padding
            }
            if (cell != null) host.perform { selectCellsTo(cell.base - 1) }
        }
        return true
    }

    // The gaps around the text belong to the cell too. Otherwise a tap near a border
    // leaves the previous cell selected and the menu edits the wrong row or column.
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.actionMasked == MotionEvent.ACTION_DOWN) {
            val bounds = Rect()
            val hit = cells.firstOrNull {
                it.getHitRect(bounds)
                bounds.inset(-padding, -padding)
                bounds.contains(event.x.toInt(), event.y.toInt())
            }
            touchDelegate = hit?.let { TouchDelegate(bounds, it) }
        }
        return super.onTouchEvent(event)
    }

    override fun onDraw(canvas: Canvas) {
        for ((index, rect) in rectangles.withIndex()) {
            val left = columnLefts[rect.left].toFloat()
            val right = columnLefts[rect.right].toFloat()
            val top = rowTops[rect.top].toFloat()
            val bottom = rowTops[rect.bottom].toFloat()
            paint.color = backgrounds[index]
            if (paint.color != Color.TRANSPARENT) canvas.drawRect(left, top, right, bottom, paint)
            if (cells[index].base - 1 in selected) {
                paint.color = (host.look.accent and 0xFFFFFF) or 0x44000000
                canvas.drawRect(left, top, right, bottom, paint)
            }
            paint.color = if (cell(node, positions[index]).isHeaderCell) host.look.ink else host.look.line
            canvas.drawRect(left, bottom - density, right, bottom, paint)
        }
    }
}

/** The shared editor stores CSS #RRGGBBAA, Android expects #AARRGGBB. */
fun tableColor(value: String?): Int {
    if (value == null || !value.startsWith('#')) return Color.TRANSPARENT
    val bits = value.substring(1).toLongOrNull(16)?.toInt() ?: return Color.TRANSPARENT
    return when (value.length) {
        9 -> Integer.rotateRight(bits, 8)
        7 -> bits or Color.BLACK
        else -> Color.TRANSPARENT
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
    private val items get() = text.projection.blocks.withIndex().filter { (_, block) ->
        val marker = block.style.marker
        block.style.level > 0 || marker is Marker.Task || marker is Marker.Section || marker is Marker.Label
    }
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
            if (marker is Marker.Section || marker is Marker.Heading && marker.canFold) {
                val closed = if (marker is Marker.Heading) marker.folded else !(marker as Marker.Section).open
                info.stateDescription = if (closed) "Collapsed" else "Expanded"
                info.isClickable = true
                info.addAction(AccessibilityNodeInfo.AccessibilityAction(AccessibilityNodeInfo.ACTION_CLICK,
                    if (closed) "Expand section" else "Collapse section"))
            }
            if (marker is Marker.Label || marker is Marker.Heading && marker.number != null) {
                val label = if (marker is Marker.Label) marker.text else "${(marker as Marker.Heading).number}."
                info.text = "$label ${block.text}"
                info.addAction(AccessibilityNodeInfo.AccessibilityAction(AccessibilityNodeInfo.ACTION_LONG_CLICK, "Numbering options"))
                info.isLongClickable = true
            }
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
                AccessibilityNodeInfo.ACTION_LONG_CLICK -> {
                    val block = text.projection.blocks.getOrNull(id) ?: return false
                    val marker = block.style.marker
                    if (marker !is Marker.Label && (marker as? Marker.Heading)?.number == null) return false
                    host.actions.numbering(block.markerPos)
                }
                AccessibilityNodeInfo.ACTION_CLICK -> {
                    text.toggle(text.projection.blocks.getOrNull(id) ?: return false)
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
