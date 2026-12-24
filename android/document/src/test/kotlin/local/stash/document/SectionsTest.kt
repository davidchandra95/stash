package local.stash.document

import org.junit.Assert.*
import org.junit.Test

class SectionsTest {
    private fun heading(title: String, level: Int = 2, numbered: Boolean = true) =
        """{"type":"heading","attrs":{"level":$level,"numbered":$numbered},"content":[{"type":"text","text":"$title"}]}"""

    @Test fun sectionTitleBodyExitAndUnwrap() {
        val editor = NoteEditor(note("""{"type":"paragraph"}"""))
        assertTrue(editor.perform { insertSection() })
        editor.type("Planting")
        editor.press(EditorKey.ENTER)
        editor.type("Sow in spring")
        val section = editor.state.doc.child(0)
        assertEquals("Planting", section.child(0).textContent)
        assertEquals("Sow in spring", section.child(1).textContent)
        editor.closeUndoGroup()
        editor.perform { toggleSection(0) }
        assertTrue(editor.state.doc.child(0).attrs["collapsed"].bool == true)
        assertEquals("collapsibleHeader", editor.state.selection.start.node(2).type.name)
        assertTrue(editor.undo())
        assertEquals(section, editor.state.doc.child(0))
        editor.press(EditorKey.ENTER)
        editor.press(EditorKey.ENTER)
        assertEquals(1, editor.state.selection.start.depth)
        editor.select(3)
        assertTrue(editor.perform { unwrapSection() })
        editor.state.doc.check()
        assertEquals(listOf("Planting", "Sow in spring"), editor.state.doc.content.children.take(2).map { it.textContent })
    }

    @Test fun enterOnTheSelectedDefaultTitleGoesToTheBody() {
        val editor = NoteEditor(note(paragraph("Before")))
        editor.perform { insertSection() }
        editor.press(EditorKey.ENTER)
        editor.type("Inside")
        assertEquals("Before", editor.state.doc.child(0).textContent)
        val section = editor.state.doc.child(1)
        assertEquals("Section", section.child(0).textContent)
        assertEquals("Inside", section.child(1).textContent)
        editor.state.doc.check()
    }

    @Test fun foldingIsLocalAndTracksRenamedDuplicateAfterAnEditAbove() {
        val doc = note(paragraph("Before"), heading("Seeds"), paragraph("Peas"), heading("Seeds"), paragraph("Beans"))
        val editor = NoteEditor(doc)
        var keys = emptySet<String>()
        editor.folds.restore(doc, keys) { keys = it }
        editor.toggleFold(doc.headings().last().pos)
        assertFalse(editor.canUndo)
        assertSame(doc, editor.state.doc)
        assertEquals(setOf("2:Seeds:1"), keys)
        editor.select(1)
        editor.type("More ")
        val second = editor.state.doc.headings().last()
        assertEquals(setOf(second.pos), editor.folds.positions)
        editor.select(second.from - 1)
        editor.type(" to buy")
        assertEquals(setOf("2:Seeds to buy:0"), keys)
        val reopened = NoteEditor(editor.state.doc)
        reopened.folds.restore(reopened.state.doc, keys) {}
        assertEquals(setOf(second.pos), reopened.folds.positions)
        reopened.reveal(reopened.state.doc.headings().last().from + 1)
        assertTrue(reopened.folds.positions.isEmpty())
    }

    @Test fun editingAtFoldBoundaryKeepsTheHiddenBody() {
        val doc = note(heading("A"), paragraph("Keep"), heading("B"), paragraph("Tail"))
        val editor = NoteEditor(doc)
        val (a, b) = doc.headings()
        editor.select(a.from - 1)
        editor.toggleFold(a.pos)
        assertTrue(editor.press(EditorKey.DELETE))
        assertTrue(editor.folds.positions.isEmpty())
        editor.select(b.pos + 1)
        editor.toggleFold(a.pos)
        assertTrue(editor.press(EditorKey.BACKSPACE))
        assertEquals(doc, editor.state.doc)
        assertTrue(editor.folds.positions.isEmpty())
        editor.select(a.from - 1)
        editor.toggleFold(a.pos)
        editor.press(EditorKey.ENTER)
        editor.type("Next")
        assertEquals(listOf("A", "Keep", "Next", "B", "Tail"), editor.state.doc.content.children.map { it.textContent })
        assertEquals(setOf(a.pos), editor.folds.positions)
        assertEquals(2, editor.state.doc.headings()[1].level)
    }

    @Test fun outlineRangesAndCountersIncludeHiddenHeadings() {
        val doc = note(heading("A"), heading("B", 3), heading("C", 3), paragraph("Body"),
            heading("D", numbered = false), heading("E", 3), heading("F"), paragraph("Tail"))
        val editor = NoteEditor(doc)
        val outline = doc.headings()
        assertEquals(outline[3].pos, outline[0].to)
        assertEquals(outline[2].pos, outline[1].to)
        assertEquals(listOf(1, 1, 2, null, 1, 2), outline.map { it.number })
        editor.toggleFold(outline[2].pos)
        editor.toggleFold(outline[0].pos)
        editor.reveal(outline[2].pos)
        assertEquals(setOf(outline[2].pos), editor.folds.positions)
        editor.perform { setNumberStart(0, 7) }
        assertEquals(listOf(7, 1, 2, null, 1, 8), editor.state.doc.headings().map { it.number })
        assertTrue(editor.state.doc.numberOptions(0)!!.canContinue)
        editor.perform { setNumberStart(0, null) }
        assertEquals(outline, editor.state.doc.headings())
    }

    @Test fun listRestartAndContinueCountOnlyNumbers() {
        fun item(kind: String) = """{"type":"mixedListItem","attrs":{"kind":"$kind"},"content":[${paragraph("Item")}]}"""
        val list = """{"type":"mixedList","attrs":{"start":3},"content":[${item("number")},${item("bullet")},${item("number")}]}"""
        val editor = NoteEditor(note(list))
        val last = 1 + editor.state.doc.child(0).child(0).nodeSize * 2
        assertEquals(4, editor.state.doc.numberOptions(last)?.current)
        assertTrue(editor.perform { setNumberStart(last, 1) })
        val second = editor.state.doc.child(0).nodeSize + 1
        assertEquals(NumberOptions(1, true, 4), editor.state.doc.numberOptions(second))
        assertTrue(editor.perform { setNumberStart(second, null) })
        editor.state.doc.check()
        assertEquals(3, editor.state.doc.child(0).childCount)
        assertEquals(4, editor.state.doc.numberOptions(last)?.current)
    }
}
