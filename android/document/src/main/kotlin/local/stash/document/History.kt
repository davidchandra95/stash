package local.stash.document

/** Undo history. Each entry holds the steps that reverse one user action. */
internal class History {
    private class Bookmark(selection: Selection) {
        private val kind = selection.kind
        private val anchor = selection.anchorCell ?: selection.anchor
        private val head = selection.headCell ?: selection.head
        fun restore(doc: Node) = when (kind) {
            Selection.Kind.ALL -> Selection.all(doc)
            Selection.Kind.NODE -> Selection.node(doc, anchor)
            Selection.Kind.CELLS -> Selection.exactCells(doc, anchor, head)
            Selection.Kind.TEXT -> Selection.text(doc, anchor, head)
        }
    }
    private class Entry(val steps: List<Step>, val selection: Bookmark)

    private var done = emptyList<Entry>()
    private var undone = emptyList<Entry>()
    private var lastTime = 0L
    private var lastRanges = emptyList<Span>()
    private var closed = true

    val canUndo get() = done.isNotEmpty()
    val canRedo get() = undone.isNotEmpty()
    /** Makes the next edit its own undo step. */
    fun close() { closed = true }

    /** Lets a failed edit leave the history as it was. */
    fun copy() = History().also {
        it.done = done
        it.undone = undone
        it.lastTime = lastTime
        it.lastRanges = lastRanges
        it.closed = closed
    }

    fun record(transaction: Transaction, appended: Boolean, time: Long) {
        if (!transaction.docChanged) {
            if (transaction.selectionSet && !appended) lastRanges = emptyList()
            return
        }
        undone = emptyList()
        val first = transaction.steps.first().map.ranges
        val adjacent = lastRanges.any { last -> first.any { it.start <= last.to && it.start + it.oldSize >= last.from } }
        val startsGroup = closed || done.isEmpty() || (!appended && (time - lastTime > GROUP_DELAY || !adjacent))
        val steps = inverted(transaction)
        done = if (startsGroup) {
            done.takeLast(LIMIT - 1) + Entry(steps, Bookmark(transaction.original.selection))
        } else {
            done.dropLast(1) + Entry(steps + done.last().steps, done.last().selection)
        }
        closed = false
        lastTime = time
        lastRanges = changedRanges(transaction)
    }

    fun undo(state: EditorState): Transaction? {
        val entry = done.lastOrNull() ?: return null
        val transaction = replay(entry, state)
        done = done.dropLast(1)
        undone = undone + Entry(inverted(transaction), Bookmark(state.selection))
        return transaction
    }
    fun redo(state: EditorState): Transaction? {
        val entry = undone.lastOrNull() ?: return null
        val transaction = replay(entry, state)
        undone = undone.dropLast(1)
        done = done + Entry(inverted(transaction), Bookmark(state.selection))
        return transaction
    }
    private fun replay(entry: Entry, state: EditorState): Transaction {
        val transaction = state.transaction()
        for (step in entry.steps) transaction.step(step)
        transaction.selection = entry.selection.restore(transaction.doc)
        closed = true
        return transaction
    }

    private companion object {
        const val GROUP_DELAY = 500L
        const val LIMIT = 200

        fun inverted(transaction: Transaction) =
            transaction.steps.indices.reversed().map { transaction.steps[it].inverted(transaction.docs[it]) }

        fun changedRanges(transaction: Transaction): List<Span> {
            var ranges = emptyList<Span>()
            for (step in transaction.steps) {
                val map = step.map
                var difference = 0
                ranges = ranges.map { Span(map.map(it.from), maxOf(map.map(it.from), map.map(it.to, -1))) } +
                    map.ranges.map {
                        val start = it.start + difference
                        difference += it.newSize - it.oldSize
                        Span(start, start + it.newSize)
                    }
            }
            return ranges
        }
    }
}
