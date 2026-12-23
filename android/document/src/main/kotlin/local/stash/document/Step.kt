package local.stash.document

/** Moves positions across one edit. */
class StepMap internal constructor(val ranges: List<Range>) {
    /** A replaced range: where it was, its old size and its new size. */
    class Range(val start: Int, val oldSize: Int, val newSize: Int)
    internal class Result(val pos: Int, val deleted: Boolean)

    internal fun map(pos: Int, side: Int = 1) = mapResult(pos, side).pos
    internal fun mapResult(pos: Int, side: Int = 1): Result {
        var difference = 0
        for (range in ranges) {
            if (range.start > pos) break
            val end = range.start + range.oldSize
            if (pos <= end) {
                val direction = if (range.oldSize == 0) side else if (pos == range.start) -1 else if (pos == end) 1 else side
                return Result(
                    range.start + difference + if (direction < 0) 0 else range.newSize,
                    if (side < 0) pos != range.start else pos != end,
                )
            }
            difference += range.newSize - range.oldSize
        }
        return Result(pos + difference, false)
    }
}

/** The maps of some steps of a [Transform]. Steps added later do not change it. */
internal class Mapping(private val maps: List<StepMap>, private val first: Int = 0) {
    private val end = maps.size
    fun map(pos: Int, side: Int = 1): Int = (first until end).fold(pos) { current, index -> maps[index].map(current, side) }
    fun mapResult(pos: Int, side: Int = 1): StepMap.Result {
        var current = pos
        var deleted = false
        for (index in first until end) {
            val result = maps[index].mapResult(current, side)
            current = result.pos
            deleted = deleted || result.deleted
        }
        return StepMap.Result(current, deleted)
    }
}

/** One reversible change to a note. */
sealed class Step {
    internal abstract fun apply(doc: Node): Node
    abstract val map: StepMap
    /** The step that undoes this one, given the note it was applied to. */
    internal abstract fun inverted(doc: Node): Step

    class Replace internal constructor(
        val from: Int, val to: Int, val slice: Slice, private val structure: Boolean = false,
    ) : Step() {
        override fun apply(doc: Node): Node {
            if (structure && contentBetween(doc, from, to)) invalidEdit("Structure replace would overwrite content")
            return doc.replace(from, to, slice)
        }
        override val map get() = StepMap(listOf(StepMap.Range(from, to - from, slice.size)))
        override fun inverted(doc: Node) = Replace(from, from + slice.size, doc.slice(from, to))
    }

    /** Replaces what surrounds a range but keeps the range itself, e.g. to wrap or unwrap blocks. */
    class ReplaceAround internal constructor(
        val from: Int, val to: Int, private val gapFrom: Int, private val gapTo: Int, val slice: Slice,
        private val insert: Int, private val structure: Boolean = false,
    ) : Step() {
        override fun apply(doc: Node): Node {
            if (structure && (contentBetween(doc, from, gapFrom) || contentBetween(doc, gapTo, to))) {
                invalidEdit("Structure gap-replace would overwrite content")
            }
            val gap = doc.slice(gapFrom, gapTo)
            if (gap.openStart != 0 || gap.openEnd != 0) invalidEdit("Gap is not a flat range")
            val inserted = slice.insertAt(insert, gap.content) ?: invalidEdit("Content does not fit in gap")
            return doc.replace(from, to, inserted)
        }
        override val map get() = StepMap(
            listOf(StepMap.Range(from, gapFrom - from, insert), StepMap.Range(gapTo, to - gapTo, slice.size - insert)),
        )
        override fun inverted(doc: Node): Step {
            val gap = gapTo - gapFrom
            return ReplaceAround(
                from, from + slice.size + gap, from + insert, from + insert + gap,
                doc.slice(from, to).removeBetween(gapFrom - from, gapTo - from), gapFrom - from, structure,
            )
        }
    }

    class AddMark internal constructor(val from: Int, val to: Int, val mark: Mark) : Step() {
        override fun apply(doc: Node): Node {
            val start = doc.resolve(from)
            return mapInline(doc, from, to, start.node(start.sharedDepth(to))) { node, parent ->
                if (node.isAtom && parent.type.allowsMark(mark.type)) node.mark(mark.addToSet(node.marks)) else node
            }
        }
        override val map get() = StepMap(emptyList())
        override fun inverted(doc: Node) = RemoveMark(from, to, mark)
    }

    class RemoveMark internal constructor(val from: Int, val to: Int, val mark: Mark) : Step() {
        override fun apply(doc: Node) =
            mapInline(doc, from, to, doc) { node, _ -> node.mark(mark.removeFromSet(node.marks)) }
        override val map get() = StepMap(emptyList())
        override fun inverted(doc: Node) = AddMark(from, to, mark)
    }

    private companion object {
        fun contentBetween(doc: Node, from: Int, to: Int): Boolean {
            val start = doc.resolve(from)
            var distance = to - from
            var depth = start.depth
            while (distance > 0 && depth > 0 && start.indexAfter(depth) == start.node(depth).childCount) {
                depth--
                distance--
            }
            if (distance <= 0) return false
            var next = start.node(depth).maybeChild(start.indexAfter(depth))
            while (distance > 0) {
                if (next == null || next.isLeaf) return true
                next = next.firstChild
                distance--
            }
            return false
        }

        fun mapInline(doc: Node, from: Int, to: Int, parent: Node, change: (Node, Node) -> Node): Node {
            fun map(fragment: Fragment, parent: Node): Fragment = Fragment.of(
                fragment.children.map { original ->
                    val child = if (original.content.size > 0) original.copy(map(original.content, original)) else original
                    if (child.isInline) change(child, parent) else child
                },
            )
            val old = doc.slice(from, to)
            return doc.replace(from, to, Slice(map(old.content, parent), old.openStart, old.openEnd))
        }
    }
}
