package local.stash.document

import kotlin.math.abs

/** A block type to use, with its attributes. */
internal class Typed(val type: NodeType, val attrs: Attrs? = null)

/** Puts empty blocks inside each other, the first one outermost. */
internal fun nest(wrappers: List<Typed>) =
    wrappers.foldRight(Fragment.EMPTY) { outer, inner -> Fragment(outer.type.create(outer.attrs, inner)) }

/** Builds up a series of steps. A failed step throws and leaves the note unchanged. */
open class Transform internal constructor(doc: Node) {
    var doc: Node = doc
        private set
    private val mutableSteps = ArrayList<Step>()
    private val mutableDocs = ArrayList<Node>()
    private val maps = ArrayList<StepMap>()

    val steps: List<Step> get() = mutableSteps
    /** The note before each step. */
    internal val docs: List<Node> get() = mutableDocs
    val docChanged: Boolean get() = steps.isNotEmpty()
    /** Where positions from before step [first] are now. */
    internal fun mapping(first: Int) = Mapping(maps, first)

    internal fun step(step: Step) {
        val next = step.apply(doc)
        mutableDocs += doc
        mutableSteps += step
        maps += step.map
        doc = next
    }
    /** Drops steps after a point, for commands that find out late that they do not apply. */
    internal fun rewind(count: Int) {
        if (count >= steps.size) return
        doc = docs[count]
        for (list in listOf(mutableDocs, mutableSteps, maps)) list.subList(count, list.size).clear()
    }

    internal fun replace(from: Int, to: Int, slice: Slice = Slice.EMPTY) {
        Fitter.step(doc, from, to, slice)?.let { step(it) }
    }
    internal fun replaceWith(from: Int, to: Int, content: Fragment) = replace(from, to, Slice(content, 0, 0))
    internal fun delete(from: Int, to: Int) = replace(from, to)
    internal fun insert(pos: Int, node: Node) = replaceWith(pos, pos, Fragment(node))

    // Structure

    internal fun lift(range: NodeRange, target: Int) {
        val gapStart = range.from.before(range.depth + 1)
        val gapEnd = range.to.after(range.depth + 1)
        var start = gapStart
        var end = gapEnd
        var before = Fragment.EMPTY
        var openStart = 0
        var splitting = false
        for (depth in range.depth downTo target + 1) {
            if (splitting || range.from.index(depth) > 0) {
                splitting = true
                before = Fragment(range.from.node(depth).copy(before))
                openStart++
            } else {
                start--
            }
        }
        var after = Fragment.EMPTY
        var openEnd = 0
        splitting = false
        for (depth in range.depth downTo target + 1) {
            if (splitting || range.to.after(depth + 1) < range.to.end(depth)) {
                splitting = true
                after = Fragment(range.to.node(depth).copy(after))
                openEnd++
            } else {
                end++
            }
        }
        val slice = Slice(before.append(after), openStart, openEnd)
        step(Step.ReplaceAround(start, end, gapStart, gapEnd, slice, before.size - openStart, structure = true))
    }

    internal fun wrap(range: NodeRange, wrappers: List<Typed>) {
        val slice = Slice(nest(wrappers), 0, 0)
        step(Step.ReplaceAround(range.start, range.end, range.start, range.end, slice, wrappers.size, structure = true))
    }

    internal fun split(pos: Int, depth: Int = 1, typesAfter: List<Typed?> = emptyList()) {
        val position = doc.resolve(pos)
        var before = Fragment.EMPTY
        var after = Fragment.EMPTY
        for (offset in 0 until depth) {
            val node = position.node(position.depth - offset)
            before = Fragment(node.copy(before))
            val override = typesAfter.getOrNull(depth - 1 - offset)
            after = Fragment(override?.type?.create(override.attrs, after) ?: node.copy(after))
        }
        step(Step.Replace(pos, pos, Slice(before.append(after), depth, depth), structure = true))
    }

    internal fun join(pos: Int, depth: Int = 1) {
        val start = steps.size
        val before = doc.resolve(pos - depth)
        val type = before.parent.type
        val newlines = newlineConversion(type)
        if (newlines == Newlines.TO_TEXT) {
            val after = doc.resolve(pos + depth)
            replaceLinebreaks(after.parent, after.before(), start)
        }
        if (type.inlineContent) {
            clearIncompatible(pos + depth - 1, type, before.parent.contentMatchAt(before.index()), newlines == null)
        }
        val mapping = mapping(start)
        val from = mapping.map(pos - depth)
        step(Step.Replace(from, mapping.map(pos + depth, -1), Slice.EMPTY, structure = true))
        if (newlines == Newlines.TO_BREAKS) {
            val full = doc.resolve(from)
            replaceNewlines(full.parent, full.before(), steps.size)
        }
    }

    private enum class Newlines { TO_TEXT, TO_BREAKS }
    /** Code blocks store line breaks as text. Other blocks use a break node. */
    private fun newlineConversion(type: NodeType): Newlines? {
        val linebreak = type.schema.linebreak
        if (!type.inlineContent || linebreak == null) return null
        val supported = type.contentMatch.matchType(linebreak) != null
        return when {
            type.preservesNewlines && !supported -> Newlines.TO_TEXT
            !type.preservesNewlines && supported -> Newlines.TO_BREAKS
            else -> null
        }
    }
    private fun replaceNewlines(node: Node, pos: Int, mapFrom: Int) {
        var offset = pos + 1
        for (child in node.content.children) {
            child.text?.forEachIndexed { index, character ->
                if (character != '\n') return@forEachIndexed
                val start = mapping(mapFrom).map(offset + index)
                replaceWith(start, start + 1, Fragment(node.type.schema.linebreak!!.create()))
            }
            offset += child.nodeSize
        }
    }
    private fun replaceLinebreaks(node: Node, pos: Int, mapFrom: Int) {
        var offset = pos + 1
        for (child in node.content.children) {
            if (child.type === child.type.schema.linebreak) {
                val start = mapping(mapFrom).map(offset)
                replaceWith(start, start + 1, Fragment(node.type.schema.text("\n")))
            }
            offset += child.nodeSize
        }
    }

    internal fun setBlockType(from: Int, to: Int, type: NodeType, attrs: Attrs) {
        val mapFrom = steps.size
        val targets = ArrayList<Pair<Node, Int>>()
        doc.nodesBetween(from, to) { node, pos, _, _ ->
            if (node.isTextblock) targets += node to pos
            !node.isTextblock
        }
        for ((node, pos) in targets) {
            if (node.hasMarkup(type, attrs) || !doc.canChangeType(mapping(mapFrom).map(pos), type)) continue
            val newlines = newlineConversion(type)
            if (newlines == Newlines.TO_TEXT) replaceLinebreaks(node, pos, mapFrom)
            clearIncompatible(mapping(mapFrom).map(pos), type, type.contentMatch, newlines == null)
            val current = mapping(mapFrom)
            val start = current.map(pos)
            val end = current.map(pos + node.nodeSize)
            val slice = Slice(Fragment(type.create(attrs, marks = node.marks)), 0, 0)
            step(Step.ReplaceAround(start, end, start + 1, end - 1, slice, 1, structure = true))
            if (newlines == Newlines.TO_BREAKS) replaceNewlines(node, pos, mapFrom)
        }
    }

    internal fun setNodeMarkup(pos: Int, type: NodeType?, attrs: Attrs?) {
        val node = doc.nodeAt(pos) ?: invalidEdit("No node at given position")
        val new = (type ?: node.type).create(attrs, marks = node.marks)
        val end = pos + node.nodeSize
        if (node.isLeaf) return replaceWith(pos, end, Fragment(new))
        if (!new.type.validContent(node.content)) invalidEdit("Invalid content for ${new.type.name}")
        step(Step.ReplaceAround(pos, end, pos + 1, end - 1, Slice(Fragment(new), 0, 0), 1, structure = true))
    }

    private fun clearIncompatible(pos: Int, type: NodeType, start: ContentMatch, clearNewlines: Boolean) {
        val node = doc.nodeAt(pos) ?: invalidEdit("No node at given position")
        var match = start
        var current = pos + 1
        val replacements = ArrayList<Step>()
        for (child in node.content.children) {
            val end = current + child.nodeSize
            val allowed = match.matchType(child.type)
            if (allowed != null) {
                match = allowed
                for (mark in child.marks) if (!type.allowsMark(mark.type)) step(Step.RemoveMark(current, end, mark))
                if (clearNewlines && !type.preservesNewlines && child.text != null) {
                    val space = Slice(Fragment(type.schema.text(" ", type.allowedMarks(child.marks))), 0, 0)
                    for (index in child.text.indices) {
                        if (child.text[index] == '\n') replacements += Step.Replace(current + index, current + index + 1, space)
                    }
                }
            } else {
                replacements += Step.Replace(current, end, Slice.EMPTY)
            }
            current = end
        }
        if (!match.validEnd) match.fillBefore(Fragment.EMPTY, toEnd = true)?.let { replaceWith(current, current, it) }
        for (replacement in replacements.asReversed()) step(replacement)
    }

    // Marks

    private class Marked(val from: Int, var to: Int, val mark: Mark)

    internal fun addMark(from: Int, to: Int, mark: Mark) {
        val removed = ArrayList<Marked>()
        val added = ArrayList<Marked>()
        doc.nodesBetween(from, to) { node, pos, parent, _ ->
            if (node.isInline && parent != null && mark !in node.marks && parent.type.allowsMark(mark.type)) {
                val start = maxOf(pos, from)
                val end = minOf(pos + node.nodeSize, to)
                val updated = mark.addToSet(node.marks)
                for (old in node.marks) if (old !in updated) removed.extend(start, start, end, old)
                added.extend(start, start, end, mark)
            }
            true
        }
        for (range in removed) step(Step.RemoveMark(range.from, range.to, range.mark))
        for (range in added) step(Step.AddMark(range.from, range.to, range.mark))
    }
    internal fun removeMark(from: Int, to: Int, type: MarkType) {
        val matched = ArrayList<Marked>()
        doc.nodesBetween(from, to) { node, pos, _, _ ->
            if (node.isInline) {
                for (mark in node.marks) {
                    if (mark.type === type) matched.extend(pos, maxOf(pos, from), minOf(pos + node.nodeSize, to), mark)
                }
            }
            true
        }
        for (range in matched) step(Step.RemoveMark(range.from, range.to, range.mark))
    }
    /** Grows the last range when it ends at [joint] with the same mark. */
    private fun MutableList<Marked>.extend(joint: Int, from: Int, to: Int, mark: Mark) {
        val last = lastOrNull()
        if (last != null && last.to == joint && last.mark == mark) last.to = to else add(Marked(from, to, mark))
    }

    // Ranges

    /** Deletes a range and any blocks it fully covers. */
    internal fun deleteRange(rangeStart: Int, rangeEnd: Int) {
        var from = rangeStart
        var to = rangeEnd
        var start = doc.resolve(from)
        var end = doc.resolve(to)
        if (start.parent.isTextblock && end.parent.isTextblock && start.start() != end.start() &&
            start.parentOffset == 0 && end.parentOffset == 0
        ) {
            val shared = start.sharedDepth(to)
            val isolated = (shared + 1..start.depth).any { start.node(it).type.isolating } ||
                (shared + 1..end.depth).any { end.node(it).type.isolating }
            if (!isolated) {
                for (depth in start.depth downTo 1) {
                    if (from != start.start(depth)) break
                    from = start.before(depth)
                }
                for (depth in end.depth downTo 1) {
                    if (to != end.start(depth)) break
                    to = end.before(depth)
                }
                start = doc.resolve(from)
                end = doc.resolve(to)
            }
        }
        val covered = coveredDepths(start, end)
        for ((index, depth) in covered.withIndex()) {
            val last = index == covered.lastIndex
            if ((last && depth == 0) || start.node(depth).type.contentMatch.validEnd) {
                return delete(start.start(depth), end.end(depth))
            }
            if (depth > 0 &&
                (last || start.node(depth - 1).canReplace(start.index(depth - 1), end.indexAfter(depth - 1)))
            ) {
                return delete(start.before(depth), end.after(depth))
            }
        }
        for (depth in 1..minOf(start.depth, end.depth)) {
            if (from - start.start(depth) == start.depth - depth && to > start.end(depth) &&
                end.end(depth) - to != end.depth - depth && start.start(depth - 1) == end.start(depth - 1) &&
                start.node(depth - 1).canReplace(start.index(depth - 1), end.index(depth - 1))
            ) {
                return delete(start.before(depth), to)
            }
        }
        delete(from, to)
    }

    /** Replaces a range, keeping the inserted content's own block type where that makes sense. */
    internal fun replaceRange(rangeStart: Int, rangeEnd: Int, slice: Slice) {
        if (slice.size == 0) return deleteRange(rangeStart, rangeEnd)
        var from = rangeStart
        var to = rangeEnd
        val start = doc.resolve(from)
        val end = doc.resolve(to)
        if (Fitter.fitsTrivially(start, end, slice)) return step(Step.Replace(from, to, slice))
        val targets = coveredDepths(start, end).toMutableList()
        if (targets.lastOrNull() == 0) targets.removeAt(targets.lastIndex)
        // A negative depth means replacing from the start of that node without covering its end.
        var preferred = -(start.depth + 1)
        targets.add(0, preferred)
        var pos = start.pos - 1
        for (depth in start.depth downTo 1) {
            val type = start.node(depth).type
            if (type.defining || type.isolating) break
            if (depth in targets) preferred = depth else if (start.before(depth) == pos) targets.add(1, -depth)
            pos--
        }
        val preferredIndex = targets.indexOf(preferred)

        val leftNodes = ArrayList<Node>()
        var content = slice.content
        for (depth in 0..slice.openStart) {
            val node = content.first ?: break
            leftNodes += node
            content = node.content
        }
        var preferredDepth = slice.openStart
        for (depth in slice.openStart - 1 downTo 0) {
            val node = leftNodes[depth]
            if (node.type.defining && !node.sameMarkup(start.node(abs(preferred) - 1))) {
                preferredDepth = depth
            } else if (node.type.defining || !node.type.isTextblock) {
                break
            }
        }
        for (offset in slice.openStart downTo 0) {
            val openDepth = (offset + preferredDepth + 1) % (slice.openStart + 1)
            val insert = leftNodes.getOrNull(openDepth) ?: continue
            for (index in targets.indices) {
                val target = targets[(index + preferredIndex) % targets.size]
                val depth = abs(target)
                val position = start.index(depth - 1)
                if (start.node(depth - 1).canReplaceWith(position, position, insert.type, insert.marks)) {
                    val closed = closeFragment(slice.content, 0, slice.openStart, openDepth, null)
                    return replace(
                        start.before(depth), if (target < 0) to else end.after(depth), Slice(closed, openDepth, slice.openEnd),
                    )
                }
            }
        }
        val count = steps.size
        for (depth in targets.asReversed()) {
            replace(from, to, slice)
            if (steps.size > count) break
            if (depth < 0) continue
            from = start.before(depth)
            to = end.after(depth)
        }
    }
    internal fun replaceRangeWith(from: Int, to: Int, node: Node) {
        val point = if (!node.isInline && from == to && doc.resolve(from).parent.content.size > 0) {
            doc.insertPoint(from, node.type)
        } else null
        replaceRange(point ?: from, point ?: to, Slice(Fragment(node), 0, 0))
    }

    private companion object {
        fun closeFragment(original: Fragment, depth: Int, oldOpen: Int, newOpen: Int, parent: Node?): Fragment {
            var fragment = original
            if (depth < oldOpen) {
                val first = fragment.first!!
                fragment = fragment.replaceChild(0, first.copy(closeFragment(first.content, depth + 1, oldOpen, newOpen, first)))
            }
            if (depth > newOpen && parent != null) {
                val match = parent.contentMatchAt(0)
                val start = match.fillBefore(fragment)!!.append(fragment)
                fragment = start.append(match.matchFragment(start)!!.fillBefore(Fragment.EMPTY, toEnd = true)!!)
            }
            return fragment
        }
        /** Depths at which a range covers everything inside the node. */
        fun coveredDepths(from: ResolvedPos, to: ResolvedPos): List<Int> {
            val result = ArrayList<Int>()
            for (depth in minOf(from.depth, to.depth) downTo 0) {
                val start = from.start(depth)
                if (start < from.pos - (from.depth - depth) || to.end(depth) > to.pos + (to.depth - depth) ||
                    from.node(depth).type.isolating || to.node(depth).type.isolating
                ) break
                if (start == to.start(depth) ||
                    (depth == from.depth && depth == to.depth && from.parent.inlineContent && to.parent.inlineContent &&
                        depth > 0 && to.start(depth - 1) == start - 1)
                ) {
                    result += depth
                }
            }
            return result
        }
    }
}

/** The depth this range can be moved out to, if any. */
internal val NodeRange.liftTarget: Int? get() {
    val content = parent.content.cutByIndex(startIndex, endIndex)
    var before = 0
    var after = 0
    for (level in depth downTo 0) {
        val node = from.node(level)
        val index = from.index(level) + before
        val end = to.indexAfter(level) - after
        if (level < depth && node.canReplace(index, end, content)) return level
        val canCut = (index == 0 || node.canReplace(index, node.childCount)) &&
            (end == node.childCount || node.canReplace(0, end))
        if (level == 0 || node.type.isolating || !canCut) return null
        if (index > 0) before = 1
        if (end < node.childCount) after = 1
    }
    return null
}

internal fun NodeRange.findWrapping(type: NodeType, attrs: Attrs? = null, inner: NodeRange = this): List<Typed>? {
    val around = parent.contentMatchAt(startIndex).findWrapping(type) ?: return null
    if (!parent.canReplaceWith(startIndex, endIndex, around.firstOrNull() ?: type)) return null
    if (inner.startIndex >= inner.endIndex) return null
    val inside = type.contentMatch.findWrapping(inner.parent.child(inner.startIndex).type) ?: return null
    val last = inside.lastOrNull() ?: type
    if (last.contentMatch.matchFragment(inner.parent.content, inner.startIndex, inner.endIndex)?.validEnd != true) return null
    return around.map { Typed(it) } + Typed(type, attrs) + inside.map { Typed(it) }
}

internal fun Node.canChangeType(pos: Int, type: NodeType): Boolean {
    val position = resolve(pos)
    return position.parent.canReplaceWith(position.index(), position.index() + 1, type)
}

internal fun Node.canSplit(pos: Int, depth: Int = 1, typesAfter: List<Typed?> = emptyList()): Boolean {
    val position = resolve(pos)
    val base = position.depth - depth
    val parent = position.parent
    val inner = typesAfter.lastOrNull()?.type ?: parent.type
    if (base < 0 || parent.type.isolating || !parent.canReplace(position.index(), parent.childCount) ||
        !inner.validContent(parent.content.cutByIndex(position.index()))
    ) return false
    var index = depth - 2
    for (level in position.depth - 1 downTo base + 1) {
        val node = position.node(level)
        val childIndex = position.index(level)
        if (node.type.isolating) return false
        var rest = node.content.cutByIndex(childIndex)
        typesAfter.getOrNull(index + 1)?.let { rest = rest.replaceChild(0, it.type.create(it.attrs)) }
        val after = typesAfter.getOrNull(index)?.type ?: node.type
        if (!node.canReplace(childIndex + 1, node.childCount) || !after.validContent(rest)) return false
        index--
    }
    val baseIndex = position.indexAfter(base)
    val type = typesAfter.firstOrNull()?.type ?: position.node(base + 1).type
    return position.node(base).canReplaceWith(baseIndex, baseIndex, type)
}

internal fun Node.canJoin(pos: Int): Boolean {
    val position = resolve(pos)
    val index = position.index()
    return joinable(position.nodeBefore, position.nodeAfter) && position.parent.canReplace(index, index + 1)
}
private fun joinable(a: Node?, b: Node?): Boolean {
    if (a == null || b == null || a.isLeaf) return false
    var match = a.contentMatchAt(a.childCount)
    for (child in b.content.children) {
        val type = if (child.type === a.type.schema.linebreak) a.type.schema.node("text") else child.type
        match = match.matchType(type) ?: return false
        if (!a.type.allowsMarks(child.marks)) return false
    }
    return match.validEnd
}
/** The nearest place, moving outward, where two sibling blocks can be joined. */
internal fun Node.joinPoint(start: Int, direction: Int): Int? {
    val position = resolve(start)
    var pos = start
    for (depth in position.depth downTo 0) {
        var index = position.index(depth)
        val before: Node?
        val after: Node?
        if (depth == position.depth) {
            before = position.nodeBefore
            after = position.nodeAfter
        } else if (direction > 0) {
            before = position.node(depth + 1)
            after = position.node(depth).maybeChild(++index)
        } else {
            before = position.node(depth).maybeChild(index - 1)
            after = position.node(depth + 1)
        }
        if (before != null && !before.isTextblock && joinable(before, after) &&
            position.node(depth).canReplace(index, index + 1)
        ) return pos
        if (depth > 0) pos = if (direction < 0) position.before(depth) else position.after(depth)
    }
    return null
}

internal fun Node.insertPoint(pos: Int, type: NodeType): Int? {
    val position = resolve(pos)
    if (position.parent.canReplaceWith(position.index(), position.index(), type)) return pos
    if (position.parentOffset == 0) {
        for (depth in position.depth - 1 downTo 0) {
            val index = position.index(depth)
            if (position.node(depth).canReplaceWith(index, index, type)) return position.before(depth + 1)
            if (index > 0) return null
        }
    }
    if (position.parentOffset == position.parent.content.size) {
        for (depth in position.depth - 1 downTo 0) {
            val index = position.indexAfter(depth)
            if (position.node(depth).canReplaceWith(index, index, type)) return position.after(depth + 1)
            if (index < position.node(depth).childCount) return null
        }
    }
    return null
}
