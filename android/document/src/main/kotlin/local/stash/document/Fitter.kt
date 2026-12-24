package local.stash.document

/**
 * Finds a valid way to put a slice into a gap, opening, closing or wrapping blocks as needed.
 *
 * `frontier` is the stack of blocks open at the left edge of the gap. Content moves from
 * `unplaced` to `placed` until the right edge can be joined again.
 */
internal class Fitter private constructor(private val from: ResolvedPos, private val to: ResolvedPos, private var unplaced: Slice) {
    private class Open(val type: NodeType, var match: ContentMatch)
    private class Fit(
        val sliceDepth: Int, val frontierDepth: Int, val parent: Node?,
        val inject: Fragment? = null, val wrap: List<NodeType> = emptyList(),
    )
    private class CloseLevel(val depth: Int, val fit: Fragment, val move: ResolvedPos)

    private val frontier = (0..from.depth).mapTo(ArrayList()) {
        Open(from.node(it).type, from.node(it).contentMatchAt(from.indexAfter(it)))
    }
    private var placed = (from.depth downTo 1).fold(Fragment.EMPTY) { inner, depth -> Fragment(from.node(depth).copy(inner)) }
    private val depth get() = frontier.size - 1

    private fun fit(): Step? {
        while (unplaced.size > 0) {
            val fit = findFit()
            if (fit != null) place(fit) else if (!openMore()) dropNode()
        }
        // Inline content after the gap may have to move into the block before it.
        val moveInline = mustMoveInline()
        val placedSize = placed.size - depth - from.depth
        val end = close(if (moveInline == null) to else from.doc.resolve(moveInline)) ?: return null
        var content = placed
        var openStart = from.depth
        var openEnd = end.depth
        while (openStart > 0 && openEnd > 0 && content.childCount == 1) {
            content = content.first!!.content
            openStart--
            openEnd--
        }
        val slice = Slice(content, openStart, openEnd)
        return when {
            moveInline != null -> Step.ReplaceAround(from.pos, moveInline, to.pos, to.end(), slice, placedSize)
            slice.size > 0 || from.pos != to.pos -> Step.Replace(from.pos, end.pos, slice)
            else -> null
        }
    }

    private fun findFit(): Fit? {
        var startDepth = unplaced.openStart
        var current = unplaced.content
        var openEnd = unplaced.openEnd
        for (level in 0 until startDepth) {
            val node = current.first!!
            if (current.childCount > 1) openEnd = 0
            if (node.type.isolating && openEnd <= level) {
                startDepth = level
                break
            }
            current = node.content
        }
        // Try to place content without wrapping it first.
        for (wrapping in listOf(false, true)) {
            for (sliceDepth in (if (wrapping) unplaced.openStart else startDepth) downTo 0) {
                val parent = if (sliceDepth > 0) contentAt(unplaced.content, sliceDepth - 1).first else null
                val first = (parent?.content ?: unplaced.content).first
                for (frontierDepth in depth downTo 0) {
                    val open = frontier[frontierDepth]
                    if (!wrapping) {
                        if (first != null) {
                            if (open.match.matchType(first.type) != null) return Fit(sliceDepth, frontierDepth, parent)
                            open.match.fillBefore(Fragment(first))?.let { return Fit(sliceDepth, frontierDepth, parent, it) }
                        } else if (parent != null && open.type.compatibleContent(parent.type)) {
                            return Fit(sliceDepth, frontierDepth, parent)
                        }
                    } else if (first != null) {
                        open.match.findWrapping(first.type)?.let { return Fit(sliceDepth, frontierDepth, parent, wrap = it) }
                    }
                    if (parent != null && open.match.matchType(parent.type) != null) break
                }
            }
        }
        return null
    }

    private fun openMore(): Boolean {
        if (maxOpen(unplaced.content, atEnd = false) <= unplaced.openStart) return false
        val more = unplaced.size > 1 && maxOpen(unplaced.content, atEnd = true) > unplaced.openEnd
        unplaced = Slice(unplaced.content, unplaced.openStart + 1, unplaced.openEnd + if (more) 1 else 0)
        return true
    }
    private fun dropNode() {
        val content = unplaced.content
        val open = unplaced.openStart
        val inner = contentAt(content, open)
        unplaced = if (inner.childCount <= 1 && open > 0) {
            val openAtEnd = content.size - open <= open + inner.size
            Slice(drop(content, open - 1, 1), open - 1, if (openAtEnd) open - 1 else unplaced.openEnd)
        } else {
            Slice(drop(content, open, 1), open, unplaced.openEnd)
        }
    }

    private fun place(fit: Fit) {
        while (depth > fit.frontierDepth) closeFrontier()
        for (type in fit.wrap) openFrontier(type)
        val slice = unplaced
        val fragment = fit.parent?.content ?: slice.content
        val openStart = slice.openStart - fit.sliceDepth
        var taken = 0
        val added = ArrayList<Node>()
        val target = frontier[fit.frontierDepth]
        if (fit.inject != null) {
            added += fit.inject.children
            target.match = target.match.matchFragment(fit.inject)!!
        }
        // How many nodes stay open at the end. Negative means none.
        var openEndCount = fragment.size + fit.sliceDepth - (slice.content.size - slice.openEnd)
        while (taken < fragment.childCount) {
            val next = fragment.child(taken)
            val matches = target.match.matchType(next.type) ?: break
            taken++
            if (taken > 1 || openStart == 0 || next.content.size > 0) {
                target.match = matches
                added += closeStart(
                    next.mark(target.type.allowedMarks(next.marks)), if (taken == 1) openStart else 0,
                    if (taken == fragment.childCount) openEndCount else -1,
                )
            }
        }
        val toEnd = taken == fragment.childCount
        if (!toEnd) openEndCount = -1
        placed = add(placed, fit.frontierDepth, Fragment.of(added))

        if (toEnd && openEndCount < 0 && fit.parent != null && fit.parent.type === frontier[depth].type && frontier.size > 1) {
            closeFrontier()
        }
        var current = fragment
        repeat(maxOf(0, openEndCount)) {
            val node = current.last!!
            frontier += Open(node.type, node.contentMatchAt(node.childCount))
            current = node.content
        }
        unplaced = when {
            !toEnd -> Slice(drop(slice.content, fit.sliceDepth, taken), slice.openStart, slice.openEnd)
            fit.sliceDepth == 0 -> Slice.EMPTY
            else -> Slice(
                drop(slice.content, fit.sliceDepth - 1, 1), fit.sliceDepth - 1,
                if (openEndCount < 0) slice.openEnd else fit.sliceDepth - 1,
            )
        }
    }

    private fun mustMoveInline(): Int? {
        if (!to.parent.isTextblock) return null
        val top = frontier[depth]
        if (!top.type.isTextblock || contentAfterFits(to, to.depth, top.type, top.match, false) == null) return null
        if (to.depth == depth && findCloseLevel(to)?.depth == depth) return null
        var level = to.depth
        var after = to.after(level)
        while (level > 1) {
            level--
            if (after != to.end(level)) break
            after++
        }
        return after
    }
    private fun findCloseLevel(to: ResolvedPos): CloseLevel? {
        for (index in minOf(depth, to.depth) downTo 0) {
            val open = frontier[index]
            val dropInner = index < to.depth && to.end(index + 1) == to.pos + (to.depth - (index + 1))
            val fit = contentAfterFits(to, index, open.type, open.match, dropInner) ?: continue
            val closes = (index - 1 downTo 0).all {
                contentAfterFits(to, it, frontier[it].type, frontier[it].match, true)?.childCount == 0
            }
            if (closes) return CloseLevel(index, fit, if (dropInner) to.doc.resolve(to.after(index + 1)) else to)
        }
        return null
    }
    private fun close(to: ResolvedPos): ResolvedPos? {
        val close = findCloseLevel(to) ?: return null
        while (depth > close.depth) closeFrontier()
        if (close.fit.childCount > 0) placed = add(placed, close.depth, close.fit)
        for (level in close.depth + 1..close.move.depth) {
            val node = close.move.node(level)
            val fill = node.type.contentMatch.fillBefore(node.content, toEnd = true, startIndex = close.move.index(level))
            openFrontier(node.type, node.attrs, fill ?: Fragment.EMPTY)
        }
        return close.move
    }
    private fun openFrontier(type: NodeType, attrs: Attrs? = null, content: Fragment = Fragment.EMPTY) {
        // While closing, the destination's remaining siblings were already checked and may not match here.
        frontier[depth].match.matchType(type)?.let { frontier[depth].match = it }
        placed = add(placed, depth, Fragment(type.create(attrs, content)))
        frontier += Open(type, type.contentMatch)
    }
    private fun closeFrontier() {
        val open = frontier.removeAt(frontier.lastIndex)
        val fill = open.match.fillBefore(Fragment.EMPTY, toEnd = true)!!
        if (fill.childCount > 0) placed = add(placed, frontier.size, fill)
    }

    companion object {
        fun step(doc: Node, from: Int, to: Int, slice: Slice): Step? {
            if (from == to && slice.size == 0) return null
            val start = doc.resolve(from)
            val end = doc.resolve(to)
            return if (fitsTrivially(start, end, slice)) Step.Replace(from, to, slice) else Fitter(start, end, slice).fit()
        }
        fun fitsTrivially(from: ResolvedPos, to: ResolvedPos, slice: Slice) =
            slice.openStart == 0 && slice.openEnd == 0 && from.start() == to.start() &&
                from.parent.canReplace(from.index(), to.index(), slice.content)

        private fun drop(fragment: Fragment, depth: Int, count: Int): Fragment {
            if (depth == 0) return fragment.cutByIndex(count)
            val first = fragment.first!!
            return fragment.replaceChild(0, first.copy(drop(first.content, depth - 1, count)))
        }
        private fun add(fragment: Fragment, depth: Int, content: Fragment): Fragment {
            if (depth == 0) return fragment.append(content)
            val last = fragment.last!!
            return fragment.replaceChild(fragment.childCount - 1, last.copy(add(last.content, depth - 1, content)))
        }
        private fun contentAt(fragment: Fragment, depth: Int) =
            (0 until depth).fold(fragment) { current, _ -> current.first!!.content }
        private fun maxOpen(fragment: Fragment, atEnd: Boolean): Int {
            var count = 0
            var current = fragment
            while (true) {
                val child = if (atEnd) current.last else current.first
                if (child == null || child.isAtom) return count
                count++
                current = child.content
            }
        }
        private fun closeStart(node: Node, openStart: Int, openEnd: Int): Node {
            if (openStart <= 0) return node
            var fragment = node.content
            if (openStart > 1) {
                val inner = closeStart(fragment.first!!, openStart - 1, if (fragment.childCount == 1) openEnd - 1 else 0)
                fragment = fragment.replaceChild(0, inner)
            }
            fragment = node.type.contentMatch.fillBefore(fragment)!!.append(fragment)
            if (openEnd <= 0) {
                fragment = fragment.append(
                    node.type.contentMatch.matchFragment(fragment)!!.fillBefore(Fragment.EMPTY, toEnd = true)!!,
                )
            }
            return node.copy(fragment)
        }
        private fun contentAfterFits(to: ResolvedPos, depth: Int, type: NodeType, match: ContentMatch, open: Boolean): Fragment? {
            val node = to.node(depth)
            val index = if (open) to.indexAfter(depth) else to.index(depth)
            if (index == node.childCount && !type.compatibleContent(node.type)) return null
            val fit = match.fillBefore(node.content, toEnd = true, startIndex = index) ?: return null
            return fit.takeIf { (index until node.childCount).all { type.allowsMarks(node.child(it).marks) } }
        }
    }
}
