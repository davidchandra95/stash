package local.stash.document

/** The note, the selection, and formatting chosen for the next typed text. */
class EditorState(val doc: Node, selection: Selection? = null, val storedMarks: List<Mark>? = null) {
    val selection: Selection = selection ?: Selection.atStart(doc)
    val schema: Schema get() = doc.type.schema
    internal fun transaction() = Transaction(this)
}

/** An edit in progress, including where the selection ends up. */
class Transaction internal constructor(val original: EditorState) : Transform(original.doc) {
    private var baseSelection = original.selection
    private var selectionSteps = 0
    private var marks = original.storedMarks
    private var marksSteps = 0
    var selectionSet: Boolean = false
        private set
    internal val schema get() = doc.type.schema

    var selection: Selection
        get() {
            if (selectionSteps < steps.size) {
                baseSelection = baseSelection.map(doc, mapping(selectionSteps))
                selectionSteps = steps.size
            }
            return baseSelection
        }
        set(value) {
            baseSelection = value
            selectionSteps = steps.size
            selectionSet = true
            marks = null
        }
    /** Any later step discards these, as moving on does while typing. */
    var storedMarks: List<Mark>?
        get() = if (marksSteps == steps.size) marks else null
        internal set(value) {
            marks = value
            marksSteps = steps.size
        }
    internal fun ensureMarks(marks: List<Mark>) {
        if ((storedMarks ?: selection.start.marks()) != marks) storedMarks = marks
    }

    internal fun state() = EditorState(doc, selection, if (selection.cursor == null) null else storedMarks)

    /** Moves the caret to the end of whatever the last step inserted. */
    internal fun selectInsertionEnd(firstStep: Int, direction: Int) {
        if (steps.size <= firstStep) return
        val range = steps.last().map.ranges.firstOrNull() ?: return
        selection = Selection.near(doc.resolve(range.start + range.newSize), direction)
    }

    internal fun deleteSelection() {
        val selection = selection
        val count = steps.size
        if (selection.kind == Selection.Kind.CELLS) return replaceCells(Slice.EMPTY)
        val across = if (selection.kind == Selection.Kind.TEXT) selection.start.marksAcross(selection.end) else null
        val range = selection.wholeTables
        deleteRange(range.from, range.to)
        selectInsertionEnd(count, 1)
        if (across != null) ensureMarks(across)
    }
    internal fun replaceSelection(content: Node, inheritMarks: Boolean = true) {
        val selection = selection
        val count = steps.size
        val node = if (!inheritMarks) content else content.mark(
            storedMarks ?: if (selection.isEmpty) selection.start.marks() else selection.start.marksAcross(selection.end).orEmpty(),
        )
        if (selection.kind == Selection.Kind.CELLS) return replaceCells(Slice(Fragment(node), 0, 0))
        val range = selection.wholeTables
        replaceRangeWith(range.from, range.to, node)
        selectInsertionEnd(count, if (node.isInline) -1 else 1)
    }
    fun insertText(text: String) = if (text.isEmpty()) deleteSelection() else replaceSelection(schema.text(text))
}
