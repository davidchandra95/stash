package local.stash.document

/** Holds one open note. Every change goes through here, so undo and the note's rules always apply. */
class NoteEditor(doc: Node) {
    var state: EditorState
        private set
    val folds = HeadingFolds()

    fun toggleFold(pos: Int) {
        val heading = state.doc.headings().find { it.pos == pos && it.to > it.from } ?: return
        val closing = pos !in folds.positions
        folds.set(state.doc, if (closing) folds.positions + pos else folds.positions - pos)
        if (closing && state.selection.to >= heading.from && state.selection.from < heading.to) {
            select(heading.from - 1)
        } else onChange?.invoke(emptyList())
    }

    fun reveal(pos: Int, to: Int = pos + 1): Boolean {
        val hidden = folds.covering(state.doc, pos, to)
        if (hidden.isEmpty()) return false
        folds.set(state.doc, folds.positions - hidden)
        onChange?.invoke(emptyList())
        return true
    }

    private var history = History()
    /** The shortcut just applied. Backspace right after it brings the typed characters back. */
    private var lastShortcut: AppliedShortcut? = null
    private class AppliedShortcut(val edit: Transaction, val from: Int, val to: Int, val text: String)

    /** Called after each change with the edits that were applied, in order. */
    var onChange: ((List<Transaction>) -> Unit)? = null

    init {
        doc.check()
        state = EditorState(doc)
        // A damaged table is made rectangular before anything tries to show or edit it.
        state = repairTables(state, null).lastOrNull()?.state() ?: state
        state = finish(state.transaction()).last().state()
    }

    /** Finds something out about the note, such as whether the selection is bold. */
    fun <T> ask(question: Transaction.() -> T): T = state.transaction().question()
    val canUndo: Boolean get() = history.canUndo
    val canRedo: Boolean get() = history.canRedo
    fun closeUndoGroup() = history.close()

    fun select(anchor: Int, head: Int = anchor) = select(Selection.text(state.doc, anchor, head))
    fun select(selection: Selection) {
        val transaction = state.transaction()
        transaction.selection = selection.normalized(state.doc) ?: selection
        lastShortcut = null
        state = transaction.state()
        folds.follow(listOf(transaction), state)
        onChange?.invoke(listOf(transaction))
    }

    /** Runs a command and records it as one undoable change. Nothing changes if it throws. */
    fun perform(time: Long = now(), command: Transaction.() -> Boolean): Boolean {
        val transaction = state.transaction()
        val handled = transaction.command()
        commit(transaction, time)
        return handled
    }

    /** Types text over a range, applying Markdown shortcuts such as `- ` and `**bold**`. */
    fun type(text: String, from: Int, to: Int, time: Long = now()): Boolean =
        applyShortcut(text, from, to, time) || perform(time) {
            if (text == " " && from == to) confirmTypedTag(from)
            replaceText(from, to, text)
        }

    fun press(key: EditorKey, time: Long = now()): Boolean {
        val cursor = state.selection.cursor
        if (cursor != null && folds.positions.isNotEmpty()) {
            val headings = state.doc.headings().filter { it.pos in folds.positions }
            val end = headings.find { cursor.pos == it.from - 1 }
            if (end != null && key == EditorKey.ENTER) return perform(time) { headingAfter(end) }
            if (end != null && key == EditorKey.DELETE) {
                toggleFold(end.pos)
                return true
            }
            if (key == EditorKey.BACKSPACE && cursor.depth > 0 && cursor.parentOffset == 0 &&
                (1 until cursor.depth).all { cursor.index(it) == 0 }) {
                headings.firstOrNull { it.to == cursor.before(1) }?.let {
                    toggleFold(it.pos)
                    return true
                }
            }
        }
        if (key == EditorKey.ENTER && cursor != null && !(cursor.depth > 1 && cursor.node(cursor.depth - 1).isListItem) &&
            applyShortcut("\n", cursor.pos, cursor.pos, time)
        ) return true
        val last = lastShortcut
        if (key == EditorKey.BACKSPACE && last != null) {
            return perform(time) {
                if (!backspaceBlockStyle()) {
                    for (index in last.edit.steps.indices.reversed()) step(last.edit.steps[index].inverted(last.edit.docs[index]))
                    val marks = doc.resolve(last.from).marks()
                    replaceWith(last.from, last.to, Fragment(schema.text(last.text, marks)))
                }
                true
            }
        }
        return perform(time) {
            if (key == EditorKey.ENTER && cursor != null) confirmTypedTag(cursor.pos)
            press(key)
        }
    }
    var markdownShortcuts = true

    private fun applyShortcut(text: String, from: Int, to: Int, time: Long): Boolean {
        if (!markdownShortcuts) return false
        val edit = state.transaction()
        try {
            if (!edit.applyShortcut(from, to, text)) return false
            edit.doc.check()
        } catch (_: DocumentError) {
            // The result does not fit at this place in the note, so the characters stay ordinary text.
            return false
        }
        val applied = commit(edit, time)
        if (applied == 1 && text != "\n") lastShortcut = AppliedShortcut(edit, from, to, text)
        return true
    }

    /** Returns how many edits were applied, counting follow-ups. */
    private fun commit(transaction: Transaction, time: Long): Int {
        val applied = finish(transaction)
        // Undo should always change something visible, so edits that end where they began are skipped.
        if (applied.last().doc != state.doc) {
            val updated = history.copy()
            applied.forEachIndexed { index, item -> updated.record(item, index > 0, time) }
            history = updated
        }
        if (transaction.docChanged || transaction.selectionSet) lastShortcut = null
        state = applied.last().state()
        folds.follow(applied, state)
        onChange?.invoke(applied)
        return applied.size
    }

    /** Adds the follow-up edits that keep a note well formed. */
    private fun finish(transaction: Transaction): List<Transaction> {
        val applied = mutableListOf(transaction)
        val before = transaction.original
        if (transaction.docChanged) {
            val words = transaction.state().transaction()
            words.checkWords(after = transaction)
            if (words.docChanged) applied += words
        }
        // There is always a paragraph to continue writing in.
        val last = transaction.doc.lastChild
        if (last != null && last.type.name != "paragraph") {
            applied += applied.last().state().transaction().apply { insert(doc.content.size, schema.node("paragraph").create()) }
        }
        if (!before.selection.isEmpty && before.selection.from == Selection.atStart(before.doc).from &&
            before.selection.to == Selection.atEnd(before.doc).to && isEmpty(transaction.doc) &&
            applied.last().doc != before.doc
        ) {
            // Deleting everything leaves a plain paragraph, not an empty heading or list.
            val clear = applied.last().state().transaction()
            clear.clearNodes()
            if (clear.docChanged) applied += clear
        }
        if (applied.last().doc !== before.doc) applied += repairTables(applied.last().state(), before.doc)
        val end = applied.last()
        end.selection.normalized(end.doc)?.let { end.selection = it }
        return applied
    }
    /** Filling a gap in a table can move other cells, so this goes on until nothing is left to repair. */
    private fun repairTables(start: EditorState, changedFrom: Node?): List<Transaction> {
        val applied = ArrayList<Transaction>()
        var state = start
        var before = changedFrom
        while (applied.size < 10) {
            val repair = state.transaction()
            repair.repairTables(before)
            if (!repair.docChanged) break
            applied += repair
            before = state.doc
            state = repair.state()
        }
        return applied
    }
    private fun isEmpty(node: Node): Boolean = !node.isText && !node.isAtom && node.content.children.all(::isEmpty)

    fun undo(): Boolean = replay { undo(state) }
    fun redo(): Boolean = replay { redo(state) }
    private fun replay(step: History.() -> Transaction?): Boolean {
        val updated = history.copy()
        val transaction = updated.step() ?: return false
        history = updated
        lastShortcut = null
        state = transaction.state()
        folds.follow(listOf(transaction), state)
        onChange?.invoke(listOf(transaction))
        return true
    }

    private companion object {
        /** Milliseconds that never jump when the clock is changed. */
        fun now() = System.nanoTime() / 1_000_000
    }
}
