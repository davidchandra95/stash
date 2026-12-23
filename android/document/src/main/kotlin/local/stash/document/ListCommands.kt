package local.stash.document

import kotlinx.serialization.json.JsonPrimitive

enum class ListKind(internal val value: String) {
    BULLET("bullet"), NUMBER("number"), TASK("task");

    /** What an item of this kind starts with. */
    internal val attrs: Attrs get() = unchecked + ("kind" to JsonPrimitive(value))
}
private val unchecked: Attrs = mapOf("checked" to JsonPrimitive(false), "doing" to JsonPrimitive(false))

internal val Node.isList get() = type.name == "mixedList"
internal val Node.isListItem get() = type.name == "mixedListItem"
val Node.listKind: ListKind? get() = attrs["kind"].string?.let { kind -> ListKind.entries.firstOrNull { it.value == kind } }
val Node.listStart: Int get() = attrs["start"].int ?: 1

internal fun Node.numberedItems(end: Int = childCount) = content.children.take(end).count { it.listKind == ListKind.NUMBER }
/** The same list, counting from another number. */
private fun Node.startingAt(number: Int): Attrs = attrs + ("start" to JsonPrimitive(number))
/** Nothing but spaces and line breaks. */
private val Node.looksEmpty get() = content.children.all { child ->
    child.type.name == "hardBreak" || child.text?.all { it.isWhitespace() || it == '\u200B' || it == '\uFEFF' } == true
}

// Bullets, numbers and tasks share one list, so a single list can mix them.

private val Transaction.listType get() = schema.node("mixedList")
private val Transaction.itemType get() = schema.node("mixedListItem")

/** The selected list items, and the selected blocks outside lists. */
private fun Transaction.targets(): Pair<List<Int>, List<Int>> {
    val items = linkedSetOf<Int>()
    val blocks = ArrayList<Int>()
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ ->
        if (!node.isTextblock) return@nodesBetween true
        val position = doc.resolve(pos + 1)
        val depth = position.innermost { it.isListItem }
        if (depth != null) {
            items += position.before(depth)
        } else if (node.type.name == "paragraph" || node.type.name == "heading") {
            blocks += pos
        }
        false
    }
    return items.toList() to blocks
}

fun Transaction.setListKind(kind: ListKind, start: Int? = null): Boolean {
    val (items, blocks) = targets()
    if (items.isEmpty() && blocks.isEmpty()) return false
    val first = steps.size
    val original = selection
    fun mapped(pos: Int) = mapping(first).map(pos)
    for ((index, pos) in items.withIndex()) {
        if (kind == ListKind.NUMBER && start != null) seedNumber(mapped(pos), start + index)
        val item = doc.nodeAt(mapped(pos))!!
        if (item.listKind != kind) setNodeMarkup(mapped(pos), null, item.attrs + kind.attrs)
    }
    for (pos in blocks.asReversed()) {
        val current = mapped(pos)
        val block = doc.nodeAt(current)!!
        selection = Selection.text(doc, current + 1, current + block.nodeSize - 1)
        if (block.type.name == "heading") setBlock("paragraph")
        if (!wrapInList(mapOf("start" to JsonPrimitive(start ?: 1)))) return false
        val wrapped = ArrayList<Pair<Int, Node>>()
        doc.nodesBetween(selection.from, selection.to) { node, itemPos, _, _ ->
            if (node.isListItem) wrapped += itemPos to node
            true
        }
        for ((itemPos, node) in wrapped) setNodeMarkup(itemPos, null, node.attrs + kind.attrs)
        joinCompatibleLists()
    }
    selection = if (original.cells != null) {
        Selection.exactCells(doc, mapped(original.anchorCell!!), mapped(original.headCell!!))
    } else {
        original.map(doc, mapping(first))
    }
    return true
}

fun Transaction.toggleListKind(kind: ListKind): Boolean {
    val (items, blocks) = targets()
    if (kind == ListKind.NUMBER && items.isEmpty() && blocks.isNotEmpty() &&
        blocks.all { doc.nodeAt(it)?.type?.name == "heading" && doc.resolve(it).depth == 0 }
    ) return toggleHeadingNumbers(blocks)
    if (items.isEmpty() || blocks.isNotEmpty() || items.any { doc.nodeAt(it)!!.listKind != kind }) return setListKind(kind)
    val first = steps.size
    for (pos in items.sortedDescending()) unwrapItem(mapping(first).map(pos))
    return true
}
private fun Transaction.toggleHeadingNumbers(headings: List<Int>): Boolean {
    val change = if (headings.all { doc.nodeAt(it)!!.isNumbered }) notNumbered else mapOf("numbered" to JsonPrimitive(true))
    for (pos in headings) setNodeMarkup(pos, null, doc.nodeAt(pos)!!.attrs + change)
    return true
}

/** Gives one item a typed number and keeps the numbers its neighbors showed before. */
private fun Transaction.seedNumber(pos: Int, start: Int) {
    val position = doc.resolve(pos)
    val list = position.parent
    val index = position.index()
    val item = doc.nodeAt(pos)!!
    if (item.listKind == ListKind.NUMBER && list.listStart + list.numberedItems(index) == start) return
    if (index < list.childCount - 1) {
        val next = list.startingAt(list.listStart + list.numberedItems(index + 1))
        split(pos + item.nodeSize, 1, listOf(Typed(list.type, next)))
    }
    if (index > 0) {
        split(pos, 1, listOf(Typed(list.type, list.startingAt(start))))
    } else {
        setNodeMarkup(position.before(), null, list.startingAt(start))
    }
}

private fun Transaction.joinCompatibleLists() {
    val from = selection.start
    fun compatible(left: Node, right: Node) = left.type === right.type &&
        (right.numberedItems() == 0 || right.listStart == left.listStart + left.numberedItems())
    var pos = from.before(from.innermost { it.isList } ?: return)
    val before = doc.resolve(pos).nodeBefore
    if (before != null && compatible(before, doc.nodeAt(pos)!!) && doc.canJoin(pos)) {
        join(pos)
        pos -= before.nodeSize
    }
    val list = doc.nodeAt(pos)!!
    val end = pos + list.nodeSize
    val after = doc.nodeAt(end)
    if (after != null && compatible(list, after) && doc.canJoin(end)) join(end)
}

/** Takes one item out of its list and keeps its contents in place. */
internal fun Transaction.unwrapItem(pos: Int) {
    val position = doc.resolve(pos)
    val list = position.parent
    val index = position.index()
    val end = pos + doc.nodeAt(pos)!!.nodeSize
    val before = if (index == 0) 0 else 1
    val after = if (index == list.childCount - 1) 0 else 1
    var slice = Fragment.EMPTY
    if (before == 1) slice = Fragment(list.copy(Fragment.EMPTY))
    if (after == 1) {
        slice = slice.append(Fragment(list.type.create(list.startingAt(list.listStart + list.numberedItems(index + 1)))))
    }
    step(Step.ReplaceAround(pos - (1 - before), end + (1 - after), pos + 1, end - 1, Slice(slice, before, after), before))
}

internal fun Transaction.wrapInList(attrs: Attrs): Boolean {
    var range = selection.start.blockRange(selection.end) ?: return false
    var outer = range
    var offset = 0
    if (range.depth >= 2 && range.from.node(range.depth - 1).type.compatibleContent(listType) && range.startIndex == 0) {
        if (range.from.index(range.depth - 1) == 0) return false
        val insert = doc.resolve(range.start - 2)
        outer = NodeRange(insert, insert, range.depth)
        if (range.endIndex < range.parent.childCount) {
            range = NodeRange(range.from, doc.resolve(range.to.end(range.depth)), range.depth)
        }
        offset = 2
    }
    val wrappers = outer.findWrapping(listType, attrs, range) ?: return false
    step(
        Step.ReplaceAround(
            range.start - offset, range.end, range.start, range.end, Slice(nest(wrappers), 0, 0), wrappers.size,
            structure = true,
        ),
    )
    val splitDepth = wrappers.size - (wrappers.indexOfLast { it.type === listType } + 1)
    var splitPos = range.start + wrappers.size - offset
    for (index in range.startIndex until range.endIndex) {
        if (index > range.startIndex && doc.canSplit(splitPos, splitDepth)) {
            split(splitPos, splitDepth)
            splitPos += 2 * splitDepth
        }
        splitPos += range.parent.child(index).nodeSize
    }
    return true
}

// Keys

internal fun Transaction.splitListItem(): Boolean {
    val from = selection.start
    val to = selection.end
    if (selection.node?.isBlock == true || from.depth < 2 || !from.sameParent(to)) return false
    val depth = from.depth
    val item = from.node(depth - 1)
    if (!item.isListItem) return false
    val paragraph = item.contentMatchAt(0).defaultType!!

    if (from.parent.content.size == 0 && item.childCount == from.indexAfter(depth - 1)) {
        if (depth < 3 || !from.node(depth - 3).isListItem ||
            from.index(depth - 2) != from.node(depth - 2).childCount - 1
        ) return false
        val depthBefore = if (from.index(depth - 1) > 0) 1 else if (from.index(depth - 2) > 0) 2 else 3
        var wrap = (depth - depthBefore downTo depth - 3).fold(Fragment.EMPTY) { inner, level -> Fragment(from.node(level).copy(inner)) }
        val depthAfter = when {
            from.indexAfter(depth - 1) < from.node(depth - 2).childCount -> 1
            from.indexAfter(depth - 2) < from.node(depth - 3).childCount -> 2
            else -> 3
        }
        val next = paragraph.createAndFill(paragraph.ownAttributes(from.parent.attrs))!!
        wrap = wrap.append(Fragment(itemType.createAndFill(null, Fragment(next))!!))
        val start = from.before(depth - (depthBefore - 1))
        replace(start, from.after(depth - depthAfter), Slice(wrap, 4 - depthBefore, 0))
        var caret: Int? = null
        doc.nodesBetween(start, doc.content.size) { node, pos, _, _ ->
            if (caret == null && node.isTextblock && node.content.size == 0) caret = pos + 1
            caret == null
        }
        caret?.let { selection = Selection.near(doc.resolve(it)) }
        return true
    }

    val types = mutableListOf(Typed(itemType, item.attrs + unchecked))
    if (to.pos == from.end()) types += Typed(paragraph, paragraph.ownAttributes(from.parent.attrs))
    val marks = storedMarks ?: if (to.parentOffset > 0) from.marks() else null
    delete(from.pos, to.pos)
    if (!doc.canSplit(from.pos, 2)) return false
    split(from.pos, 2, types)
    if (marks != null) ensureMarks(marks.filter { it.type.name != "link" })
    return true
}

private fun Transaction.selectedItems() =
    selection.start.blockRange(selection.end) { it.firstChild?.isListItem == true }

fun Transaction.sinkListItem(): Boolean {
    val range = selectedItems()
    if (range == null || range.startIndex == 0) return false
    val parent = range.parent
    val before = parent.child(range.startIndex - 1)
    if (!before.isListItem) return false
    val nested = before.lastChild?.type === parent.type
    val open = if (nested) 3 else 1
    val inner = if (nested) Fragment(itemType.create()) else Fragment.EMPTY
    val slice = Slice(Fragment(itemType.create(null, Fragment(parent.type.create(null, inner)))), open, 0)
    step(Step.ReplaceAround(range.start - open, range.end, range.start, range.end, slice, 1, structure = true))
    return true
}

fun Transaction.liftListItem(): Boolean {
    val range = selectedItems() ?: return false
    return if (range.depth > 0 && range.from.node(range.depth - 1).isListItem) liftToOuterList(range) else liftOutOfList(range)
}
private fun Transaction.liftToOuterList(original: NodeRange): Boolean {
    var range = original
    val first = steps.size
    val end = range.end
    val endOfList = range.to.end(range.depth)
    if (end < endOfList) {
        // Items after the lifted ones become children of the last lifted item.
        val slice = Slice(Fragment(itemType.create(null, Fragment(range.parent.copy(Fragment.EMPTY)))), 1, 0)
        step(Step.ReplaceAround(end - 1, endOfList, end, endOfList, slice, 1, structure = true))
        range = NodeRange(doc.resolve(range.from.pos), doc.resolve(endOfList), range.depth)
    }
    lift(range, range.liftTarget ?: return false)
    val after = doc.resolve(mapping(first).map(end, -1) - 1)
    if (doc.canJoin(after.pos) && after.nodeBefore?.type === after.nodeAfter?.type) join(after.pos)
    return true
}
private fun Transaction.liftOutOfList(range: NodeRange): Boolean {
    val list = range.parent
    val first = steps.size
    var pos = range.end
    for (index in range.endIndex - 1 downTo range.startIndex + 1) {
        pos -= list.child(index).nodeSize
        delete(pos - 1, pos + 1)
    }
    val start = doc.resolve(range.start)
    val item = start.nodeAfter!!
    if (mapping(first).map(range.end) != range.start + item.nodeSize) return false
    val before = if (range.startIndex == 0) 0 else 1
    val after = if (range.endIndex == list.childCount) 0 else 1
    val parent = start.node(start.depth - 1)
    val index = start.index(start.depth - 1)
    val content = item.content.append(if (after == 0) Fragment.EMPTY else Fragment(list))
    if (!parent.canReplace(index + before, index + 1, content)) return false
    val end = start.pos + item.nodeSize
    val slice = Fragment(List(before + after) { list.copy(Fragment.EMPTY) })
    step(
        Step.ReplaceAround(
            start.pos - (1 - before), end + (1 - after), start.pos + 1, end - 1, Slice(slice, before, after), before,
        ),
    )
    return true
}

internal fun Transaction.updateItem(attrs: Attrs) {
    var last: Pair<Int, Node>? = null
    doc.nodesBetween(selection.from, selection.to) { node, pos, _, _ ->
        if (node.isListItem) last = pos to node
        true
    }
    last?.let { (pos, node) -> setNodeMarkup(pos, null, node.attrs + attrs) }
}

internal fun Transaction.enterInList(): Boolean {
    val from = selection.start
    val depth = from.depth
    if (selection.node?.isBlock == true || depth < 2 || !from.sameParent(selection.end) || !from.node(depth - 1).isListItem) {
        return false
    }
    if (!selection.isEmpty || !from.parent.looksEmpty) return splitListItem()

    val atLastChild = from.node(depth - 1).childCount == from.indexAfter(depth - 1)
    fun clear() {
        if (from.parent.content.size > 0) delete(from.start(), from.end())
    }
    if (depth > 2 && from.node(depth - 3).isListItem) {
        val parentKind = (from.node(depth - 3).listKind ?: ListKind.BULLET).attrs
        clear()
        if (atLastChild && from.index(depth - 2) == from.node(depth - 2).childCount - 1) {
            return splitListItem().also { updateItem(parentKind) }
        }
        if (from.index(depth - 1) == 0) return liftListItem().also { updateItem(parentKind) }
        return liftEmptyBlock()
    }
    if (atLastChild) {
        clear()
        return liftEmptyBlock()
    }
    if (from.index(depth - 1) == 0) {
        clear()
        return liftListItem()
    }
    return splitListItem()
}

internal fun Transaction.backspaceInList(): Boolean {
    if (!selection.isEmpty) return false
    val from = selection.start
    if (!isActive(itemType)) {
        if (!doc.resolve(maxOf(0, from.pos - 2)).parent.isList || from.depth == 0) return false
        // Just after a list: move this block into the last item, then join it with the item's text.
        val list = doc.resolve(from.before() - 1)
        var last: Int? = null
        list.parent.descendants { node, pos, _, _ ->
            if (node.isListItem) last = pos
            true
        }
        val target = doc.resolve(list.start() + (last ?: return false) + 1).end()
        val moved = doc.slice(from.start() - 1, from.end() + 1)
        val first = steps.size
        deleteRange(from.start() - 1, from.end() + 1)
        val pos = mapping(first).map(target)
        replaceWith(pos, pos, moved.content)
        selection = Selection.text(doc, maxOf(pos - 1, 0))
        return joinForward()
    }
    val depth = from.depth - 1
    if (from.parentOffset > 0 || depth <= 0 || !from.node(depth).isListItem || from.index(depth) > 0) return false
    return liftListItem()
}

internal fun Transaction.deleteInList(): Boolean {
    val from = selection.start
    if (!isActive(itemType)) return false
    val depth = from.innermost { it.isListItem } ?: return false
    if (selection.anchor + 1 != from.end(depth) || !(selection.isEmpty || !from.sameParent(selection.end))) return false
    val probe = from.pos - (from.depth - depth) + 4
    val next = if (probe <= doc.content.size) doc.resolve(probe) else null
    // What follows the last item of a list in a table cell belongs to the next cell.
    if (next != null && next.cellAround != from.cellAround) return false
    val nextDepth = next?.innermost { it.isListItem }
    if (nextDepth != null && nextDepth > depth) {
        selection = Selection.near(doc.resolve(minOf(from.pos + 4, doc.content.size)))
        val lifted = isActive(itemType) && liftSelection()
        return joinBackward() && lifted
    }
    if (nextDepth != null && nextDepth < depth) {
        val forward = joinForward()
        return joinBackward() && forward
    }
    val point = doc.joinPoint(from.pos, 1) ?: return false
    // The nearest thing to join can be the cell itself, when only a paragraph follows the list.
    val cell = from.innermost { it.type.isolating }
    if (cell != null && point >= from.after(cell)) return false
    val first = steps.size
    return try {
        join(point, 2)
        true
    } catch (_: DocumentError) {
        // The two do not fit together, so Delete does something else.
        rewind(first)
        false
    }
}

/** The kind of the innermost list item that holds the start of the selection. */
val EditorState.listKind: ListKind? get() {
    val start = selection.start
    return start.innermost { it.listKind != null }?.let { start.node(it).listKind }
}
