package local.stash.document

/** Replaces a range with a slice whose open sides already line up. */
internal fun Node.replace(from: Int, to: Int, slice: Slice): Node {
    val start = resolve(from)
    val end = resolve(to)
    if (slice.openStart > start.depth) invalidEdit("Inserted content is deeper than its destination")
    if (start.depth - slice.openStart != end.depth - slice.openEnd) invalidEdit("Inconsistent open depths")
    return replaceOuter(start, end, slice, 0)
}

private fun replaceOuter(from: ResolvedPos, to: ResolvedPos, slice: Slice, depth: Int): Node {
    val index = from.index(depth)
    val node = from.node(depth)
    if (index == to.index(depth) && depth < from.depth - slice.openStart) {
        return node.copy(node.content.replaceChild(index, replaceOuter(from, to, slice, depth + 1)))
    }
    if (slice.content.size == 0) return close(node, twoWay(from, to, depth))
    if (slice.openStart == 0 && slice.openEnd == 0 && from.depth == depth && to.depth == depth) {
        return close(
            node, node.content.cut(0, from.parentOffset).append(slice.content).append(node.content.cut(to.parentOffset)),
        )
    }
    // Wrap the slice in the parents of the destination, so both sides have equal depth.
    val extra = from.depth - slice.openStart
    var wrapped = from.node(extra).copy(slice.content)
    for (level in extra - 1 downTo 0) wrapped = from.node(level).copy(Fragment(wrapped))
    val start = wrapped.resolve(slice.openStart + extra)
    val end = wrapped.resolve(wrapped.content.size - slice.openEnd - extra)
    return close(node, threeWay(from, start, end, to, depth))
}

private fun checkJoin(main: Node, sub: Node) {
    if (!sub.type.compatibleContent(main.type)) invalidEdit("Cannot join ${sub.type.name} onto ${main.type.name}")
}
private fun joinable(before: ResolvedPos, after: ResolvedPos, depth: Int): Node =
    before.node(depth).also { checkJoin(it, after.node(depth)) }
private fun close(node: Node, content: Fragment): Node {
    if (!node.type.validContent(content)) invalidEdit("Invalid content for node ${node.type.name}")
    return node.copy(content)
}
private fun addRange(start: ResolvedPos?, end: ResolvedPos?, depth: Int, target: MutableList<Node>) {
    val node = (end ?: start)!!.node(depth)
    var startIndex = 0
    val endIndex = end?.index(depth) ?: node.childCount
    if (start != null) {
        startIndex = start.index(depth)
        if (start.depth > depth) {
            startIndex++
        } else if (start.textOffset > 0) {
            target.addNode(start.nodeAfter!!)
            startIndex++
        }
    }
    for (index in startIndex until endIndex) target.addNode(node.child(index))
    if (end != null && end.depth == depth && end.textOffset > 0) target.addNode(end.nodeBefore!!)
}
private fun threeWay(from: ResolvedPos, start: ResolvedPos, end: ResolvedPos, to: ResolvedPos, depth: Int): Fragment {
    val openStart = if (from.depth > depth) joinable(from, start, depth + 1) else null
    val openEnd = if (to.depth > depth) joinable(end, to, depth + 1) else null
    val content = ArrayList<Node>()
    addRange(null, from, depth, content)
    if (openStart != null && openEnd != null && start.index(depth) == end.index(depth)) {
        checkJoin(openStart, openEnd)
        content.addNode(close(openStart, threeWay(from, start, end, to, depth + 1)))
    } else {
        if (openStart != null) content.addNode(close(openStart, twoWay(from, start, depth + 1)))
        addRange(start, end, depth, content)
        if (openEnd != null) content.addNode(close(openEnd, twoWay(end, to, depth + 1)))
    }
    addRange(to, null, depth, content)
    return Fragment(content)
}
private fun twoWay(from: ResolvedPos, to: ResolvedPos, depth: Int): Fragment {
    val content = ArrayList<Node>()
    addRange(null, from, depth, content)
    if (from.depth > depth) content.addNode(close(joinable(from, to, depth + 1), twoWay(from, to, depth + 1)))
    addRange(to, null, depth, content)
    return Fragment(content)
}
