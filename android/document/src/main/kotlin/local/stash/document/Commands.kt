package local.stash.document

import kotlinx.serialization.json.JsonPrimitive

/*
 * Editing commands shared by keys, menus and the toolbar.
 *
 * Each returns whether it applied. A command that does not apply normally leaves the
 * transaction alone; the few that change it first match the TipTap editor, where a later
 * command then finishes the job.
 */

// Queries

internal fun Transaction.isActive(type: NodeType, attrs: Attrs = emptyMap()): Boolean {
    val from = selection.from
    val to = selection.to
    var found = false
    var covered = 0
    doc.nodesBetween(from, to) { node, pos, _, _ ->
        if (node.type === type && attrs.all { node.attrs[it.key] == it.value }) {
            found = true
            covered += minOf(to, pos + node.nodeSize) - maxOf(from, pos)
        }
        true
    }
    return if (from == to) found else covered >= to - from
}
fun Transaction.isActive(name: String, attrs: Attrs = emptyMap()): Boolean = isActive(schema.node(name), attrs)

fun Transaction.isMarkActive(name: String): Boolean {
    val type = schema.mark(name)
    if (selection.isEmpty) return (storedMarks ?: selection.start.marks()).any { it.type === type }
    var total = 0
    var matched = 0
    var excluded = 0
    for (range in selection.ranges) {
        doc.nodesBetween(range.from, range.to) { node, pos, _, _ ->
            if (node.inlineContent && !node.type.allowsMark(type)) return@nodesBetween false
            if (!node.isText && node.marks.isEmpty()) return@nodesBetween true
            val size = minOf(range.to, pos + node.nodeSize) - maxOf(range.from, pos)
            total += size
            for (mark in node.marks) {
                if (mark.type === type) matched += size else if (mark.type.excludes(type)) excluded += size
            }
            true
        }
    }
    return total > 0 && matched > 0 && matched + excluded >= total
}

// Marks

fun Transaction.toggleMark(name: String, attrs: Attrs = emptyMap()): Boolean {
    val type = schema.mark(name)
    val original = selection
    if (isMarkActive(name)) {
        if (!original.isEmpty) for (range in original.ranges) removeMark(range.from, range.to, type)
        ensureMarks((storedMarks ?: selection.headPos.marks()).filter { it.type !== type })
        return true
    }
    if (original.isEmpty) {
        val cursor = original.cursor
        if (cursor == null || !cursor.parent.type.allowsMark(type)) return false
        ensureMarks(type.create(attrs).addToSet(storedMarks ?: cursor.marks()))
        return true
    }
    for (range in original.ranges) addMark(range.from, range.to, type.create(attrs))
    return docChanged
}

// Blocks

/**
 * [attrs] leaves out defaults. Across several blocks that keeps matching blocks applicable,
 * so setting a mixed selection never unwraps its lists.
 */
private fun Transaction.canSetBlock(type: NodeType, attrs: Attrs): Boolean {
    var applicable = false
    for (range in selection.ranges) {
        doc.nodesBetween(range.from, range.to) { node, pos, _, _ ->
            if (!applicable && node.isTextblock && !node.hasMarkup(type, attrs, node.marks)) {
                applicable = node.type === type || doc.canChangeType(pos, type)
            }
            !applicable
        }
    }
    return applicable
}
fun Transaction.setBlock(name: String, attrs: Attrs = emptyMap()): Boolean {
    val type = schema.node(name)
    var wanted = attrs
    if (selection.anchorPos.sameParent(selection.headPos)) {
        val current = selection.anchorPos.parent
        wanted = (if (current.type === type) current.attrs else type.ownAttributes(current.attrs)) + attrs
    }
    if (!canSetBlock(type, wanted)) clearNodes()
    if (!canSetBlock(type, wanted)) return false
    val first = steps.size
    for (range in selection.ranges) {
        val mapping = mapping(first)
        setBlockType(mapping.map(range.from), mapping.map(range.to), type, wanted)
    }
    return true
}
fun Transaction.toggleHeading(level: Int): Boolean {
    val attrs = mapOf("level" to JsonPrimitive(level))
    return if (isActive("heading", attrs)) setBlock("paragraph") else setBlock("heading", attrs)
}
fun Transaction.toggleQuote(): Boolean {
    if (isActive("blockquote")) return liftSelection()
    val range = selection.start.blockRange(selection.end) ?: return false
    wrap(range, range.findWrapping(schema.node("blockquote")) ?: return false)
    return true
}
internal fun Transaction.liftSelection() = liftRange(selection.start.blockRange(selection.end))
private fun Transaction.liftRange(range: NodeRange?): Boolean {
    lift(range ?: return false, range.liftTarget ?: return false)
    return true
}

/** Turns every selected block into a plain, unnested paragraph. */
internal fun Transaction.clearNodes() {
    val first = steps.size
    val nodes = ArrayList<Pair<Node, Int>>()
    for (range in selection.ranges) {
        doc.nodesBetween(range.from, range.to) { node, pos, _, _ ->
            if (!node.isText) nodes += node to pos
            true
        }
    }
    for ((node, pos) in nodes) {
        val mapping = mapping(first)
        val from = doc.resolve(mapping.map(pos))
        val range = from.blockRange(doc.resolve(mapping.map(pos + node.nodeSize))) ?: continue
        val target = range.liftTarget
        if (node.type.isTextblock) setNodeMarkup(range.start, from.parent.contentMatchAt(from.index()).defaultType, null)
        if (target != null) lift(range, target)
    }
}

// Line breaks

internal fun Transaction.newlineInCode(): Boolean {
    if (!selection.headPos.parent.type.code || !selection.headPos.sameParent(selection.anchorPos)) return false
    insertText("\n")
    return true
}
fun Transaction.insertHardBreak(): Boolean {
    if (newlineInCode()) return true
    if (selection.start.parent.type.isolating) return false
    val marks = marksToKeep()
    val count = steps.size
    replaceWith(selection.from, selection.to, Fragment(schema.node("hardBreak").create()))
    selectInsertionEnd(maxOf(count, steps.size - 1), -1)
    if (marks != null) ensureMarks(marks)
    return true
}
/** Formatting that carries over to the next line. Links do not. */
private fun Transaction.marksToKeep() =
    (storedMarks ?: if (selection.end.parentOffset > 0) selection.start.marks() else null)?.filter { it.type.name != "link" }

internal fun Transaction.createParagraphNear(): Boolean {
    val from = selection.start
    val to = selection.end
    if (selection.kind == Selection.Kind.ALL || from.parent.inlineContent || to.parent.inlineContent) return false
    val type = to.parent.contentMatchAt(to.indexAfter()).defaultTextblock ?: return false
    val side = if (from.parentOffset == 0 && to.index() < to.parent.childCount) from.pos else to.pos
    insert(side, type.createAndFill()!!)
    selection = Selection.text(doc, side + 1)
    return true
}
internal fun Transaction.liftEmptyBlock(): Boolean {
    val cursor = selection.cursor
    if (cursor == null || cursor.parent.content.size > 0) return false
    if (cursor.depth > 1 && cursor.after() != cursor.end(cursor.depth - 1) && doc.canSplit(cursor.before())) {
        split(cursor.before())
        return true
    }
    return liftRange(cursor.blockRange())
}
internal fun Transaction.splitBlock(): Boolean {
    val from = selection.start
    val to = selection.end
    if (selection.node?.isBlock == true) {
        if (from.parentOffset == 0 || !doc.canSplit(from.pos)) return false
        split(from.pos)
        return true
    }
    if (!from.parent.isBlock || from.depth == 0) return false
    val atEnd = to.parentOffset == to.parent.content.size
    val fallback = from.node(from.depth - 1).contentMatchAt(from.indexAfter(from.depth - 1)).defaultTextblock
    val next = listOfNotNull(fallback?.let { Typed(it, it.ownAttributes(from.parent.attrs)) })
    var types = if (atEnd) next else emptyList()
    var can = doc.canSplit(from.pos, 1, types)
    if (types.isEmpty() && !can && fallback != null && doc.canSplit(from.pos, 1, listOf(Typed(fallback)))) {
        can = true
        types = next
    }
    val marks = marksToKeep()
    if (can) {
        val count = steps.size
        if (selection.kind == Selection.Kind.TEXT && !selection.isEmpty) deleteSelection()
        // Deleting across blocks can leave a different block here, so the split is checked again.
        val pos = mapping(count).map(from.pos)
        if (!doc.canSplit(pos, 1, types)) {
            types = emptyList()
            if (!doc.canSplit(pos)) return true
        }
        split(pos, 1, types)
        if (fallback != null && !atEnd && from.parentOffset == 0 && from.parent.type !== fallback) {
            val first = doc.resolve(mapping(count).map(from.before()))
            val node = first.nodeAfter
            // Deleting across blocks can leave a list here, which cannot become a paragraph.
            if (node != null && fallback.validContent(node.content) &&
                from.node(from.depth - 1).canReplaceWith(first.index(), first.index() + 1, fallback)
            ) {
                setNodeMarkup(first.pos, fallback, null)
            }
        }
    }
    if (marks != null) ensureMarks(marks)
    return can
}

// Joining and deleting

private fun Transaction.cutBefore(position: ResolvedPos): ResolvedPos? {
    if (position.parent.type.isolating) return null
    for (depth in position.depth - 1 downTo 0) {
        if (position.index(depth) > 0) return doc.resolve(position.before(depth + 1))
        if (position.node(depth).type.isolating) break
    }
    return null
}
private fun Transaction.cutAfter(position: ResolvedPos): ResolvedPos? {
    if (position.parent.type.isolating) return null
    for (depth in position.depth - 1 downTo 0) {
        if (position.index(depth) + 1 < position.node(depth).childCount) return doc.resolve(position.after(depth + 1))
        if (position.node(depth).type.isolating) break
    }
    return null
}
private fun hasTextblock(node: Node, atEnd: Boolean, only: Boolean = false): Boolean {
    var current: Node? = node
    while (current != null) {
        if (current.isTextblock) return true
        if (only && current.childCount != 1) return false
        current = if (atEnd) current.lastChild else current.firstChild
    }
    return false
}

internal fun Transaction.deleteSelectionIfAny(): Boolean {
    if (selection.isEmpty) return false
    deleteRange(selection.from, selection.to)
    if (!selection.isEmpty) selection = Selection.near(selection.start)
    return true
}

internal fun Transaction.joinBackward(): Boolean {
    val cursor = selection.cursor
    if (cursor == null || cursor.parentOffset > 0) return false
    val cut = cutBefore(cursor) ?: return liftRange(cursor.blockRange())
    val before = cut.nodeBefore!!
    if (deleteBarrier(cut, -1)) return true
    if (cursor.parent.content.size == 0 && (hasTextblock(before, atEnd = true) || before.isSelectable)) {
        for (depth in cursor.depth downTo 1) {
            if (deleteShrinking(cursor.before(depth), cursor.after(depth))) {
                if (hasTextblock(before, atEnd = true)) {
                    val pos = mapping(steps.size - 1).map(cut.pos, -1)
                    Selection.find(doc.resolve(pos), -1)?.let { selection = it }
                } else {
                    selection = Selection.node(doc, cut.pos - before.nodeSize)
                }
                return true
            }
            if (depth == 1 || cursor.node(depth - 1).childCount > 1) break
        }
    }
    if (before.isAtom && cut.depth == cursor.depth - 1) {
        delete(cut.pos - before.nodeSize, cut.pos)
        return true
    }
    return false
}
internal fun Transaction.joinForward(): Boolean {
    val cursor = selection.cursor
    if (cursor == null || cursor.parentOffset < cursor.parent.content.size) return false
    val cut = cutAfter(cursor) ?: return false
    val after = cut.nodeAfter!!
    if (deleteBarrier(cut, 1)) return true
    if (cursor.parent.content.size == 0 && (hasTextblock(after, atEnd = false) || after.isSelectable) &&
        deleteShrinking(cursor.before(), cursor.after())
    ) {
        val pos = mapping(steps.size - 1).map(cut.pos)
        if (hasTextblock(after, atEnd = false)) {
            Selection.find(doc.resolve(pos), 1)?.let { selection = it }
        } else {
            selection = Selection.node(doc, pos)
        }
        return true
    }
    if (after.isAtom && cut.depth == cursor.depth - 1) {
        delete(cut.pos, cut.pos + after.nodeSize)
        return true
    }
    return false
}
private fun Transaction.deleteShrinking(from: Int, to: Int): Boolean {
    val step = Fitter.step(doc, from, to, Slice.EMPTY)
    val shrinks = when (step) {
        is Step.Replace -> step.slice.size < step.to - step.from
        is Step.ReplaceAround -> step.slice.size < step.to - step.from
        else -> false
    }
    if (shrinks) step(step!!)
    return shrinks
}

private fun Transaction.deleteBarrier(cut: ResolvedPos, direction: Int): Boolean {
    val before = cut.nodeBefore!!
    val after = cut.nodeAfter!!
    val isolated = before.type.isolating || after.type.isolating
    if (!isolated && joinOrClear(cut)) return true

    val end = cut.pos + after.nodeSize
    val canDeleteAfter = !isolated && cut.parent.canReplace(cut.index(), cut.index() + 1)
    if (canDeleteAfter) {
        val match = before.contentMatchAt(before.childCount)
        val wrapping = match.findWrapping(after.type)
        if (wrapping != null && match.matchType(wrapping.firstOrNull() ?: after.type)?.validEnd == true) {
            val slice = Slice(Fragment(before.copy(nest(wrapping.map { Typed(it) }))), 1, 0)
            step(Step.ReplaceAround(cut.pos - 1, end, cut.pos, end, slice, wrapping.size, structure = true))
            val joinAt = doc.resolve(end + 2 * wrapping.size)
            if (joinAt.nodeAfter?.type === before.type && doc.canJoin(joinAt.pos)) join(joinAt.pos)
            return true
        }
    }

    val following = if (after.type.isolating || (direction > 0 && isolated)) null else Selection.find(cut, 1)
    val range = following?.start?.blockRange(following.end)
    val target = range?.liftTarget
    if (target != null && target >= cut.depth) {
        lift(range, target)
        return true
    }

    if (canDeleteAfter && hasTextblock(after, atEnd = false, only = true) && hasTextblock(before, atEnd = true)) {
        val wrap = generateSequence(before) { if (it.isTextblock) null else it.lastChild!! }.toList()
        val afterPath = generateSequence(after) { if (it.isTextblock) null else it.firstChild!! }.toList()
        val at = wrap.last()
        if (at.canReplace(at.childCount, at.childCount, afterPath.last().content)) {
            val joined = wrap.foldRight(Fragment.EMPTY) { outer, inner -> Fragment(outer.copy(inner)) }
            step(
                Step.ReplaceAround(
                    cut.pos - wrap.size, end, cut.pos + afterPath.size, end - afterPath.size,
                    Slice(joined, wrap.size, 0), 0, structure = true,
                ),
            )
            return true
        }
    }
    return false
}
private fun Transaction.joinOrClear(cut: ResolvedPos): Boolean {
    val before = cut.nodeBefore
    val after = cut.nodeAfter
    if (before == null || after == null || !before.type.compatibleContent(after.type)) return false
    val index = cut.index()
    if (before.content.size == 0 && cut.parent.canReplace(index - 1, index)) {
        delete(cut.pos - before.nodeSize, cut.pos)
        return true
    }
    if (!cut.parent.canReplace(index, index + 1) || !(after.isTextblock || doc.canJoin(cut.pos))) return false
    join(cut.pos)
    return true
}

internal fun Transaction.selectNode(direction: Int): Boolean {
    if (!selection.isEmpty) return false
    val head = selection.headPos
    var cut = head
    if (head.parent.isTextblock) {
        if (head.parentOffset != if (direction < 0) 0 else head.parent.content.size) return false
        cut = (if (direction < 0) cutBefore(head) else cutAfter(head)) ?: return false
    }
    val node = if (direction < 0) cut.nodeBefore else cut.nodeAfter
    if (node == null || !node.isSelectable) return false
    selection = Selection.node(doc, if (direction < 0) cut.pos - node.nodeSize else cut.pos)
    return true
}
/** Removes the empty block that holds the caret. */
internal fun Transaction.deleteCurrentNode(): Boolean {
    val position = selection.anchorPos
    if (position.parent.content.size > 0 || position.depth == 0) return false
    delete(position.before(), position.after())
    return true
}
