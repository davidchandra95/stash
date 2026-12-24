package local.stash.document

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TableMenuTest {
    private fun editor() = NoteEditor(note("""{"type":"paragraph"}"""))

    @Test fun rowBelowMovesToTheFirstNewCellAndUndoRestoresTheTable() {
        val editor = editor()
        editor.perform { insertTable(rows = 3, columns = 2, headerRow = true) }
        editor.type("Item")
        editor.perform { moveToCell(1) }
        editor.type("Detail")
        editor.perform { addRowAndEnter() }
        editor.type("Pears")
        val doc = editor.state.doc
        val table = doc.child(0)
        assertEquals(4, table.childCount)
        assertEquals("Detail", table.child(0).child(1).textContent)
        assertEquals("Pears", table.child(1).child(0).textContent)
        editor.closeUndoGroup()
        editor.perform { deleteTable() }
        assertFalse(editor.ask { isInTable })
        editor.undo()
        assertEquals(doc, editor.state.doc)
    }

    @Test fun keepTheLastRowAndColumn() {
        val editor = editor()
        editor.perform { insertTable(rows = 1, columns = 1, headerRow = false) }
        assertFalse(editor.ask { canDeleteRow || canDeleteColumn })
        editor.perform { addColumn(after = true) }
        assertTrue(editor.ask { canDeleteColumn && !canDeleteRow })
        editor.perform { addRowAndEnter() }
        assertTrue(editor.ask { canDeleteRow && canDeleteColumn })
        editor.perform { deleteColumn() }
        assertTrue(editor.ask { canDeleteRow && !canDeleteColumn })
        editor.perform { deleteRow() }
        assertFalse(editor.ask { canDeleteRow || canDeleteColumn })
    }

    @Test fun insertBeforeAndAfterStartsEditingTheNewCell() {
        val editor = editor()
        editor.perform { insertTable(2, 2, true) }
        editor.type("Plant")
        editor.perform { addColumnAndEnter(after = true) }
        editor.type("Place")
        editor.perform { addColumnAndEnter(after = false) }
        editor.type("Cost")
        val header = editor.state.doc.child(0).child(0)
        assertEquals(listOf("Plant", "Cost", "Place", ""), header.content.children.map { it.textContent })
        editor.perform { addRowAndEnter(after = false) }
        editor.type("New")
        assertEquals("New", editor.state.doc.child(0).child(0).child(0).textContent)
    }

    @Test fun mergeSplitAndUndoPreserveContentAndColumnWidths() {
        val editor = editor()
        editor.perform { insertTable(2, 2, true) }
        editor.type("Mint")
        editor.perform { resizeColumn(200) }
        editor.perform { moveToCell(1) }
        editor.type("Tea")
        val before = editor.state.doc
        editor.perform { selectCellsTo(2) }
        assertTrue(editor.ask { canMergeCells })
        editor.closeUndoGroup()
        editor.perform { mergeCells() && finishCellSelection() }
        val merged = editor.state.doc
        val single = merged.child(0).child(0).child(0)
        assertEquals(2, single.colspan)
        assertEquals("MintTea", single.textContent)
        assertEquals(listOf(200, 0), single.columnWidths)
        assertTrue(editor.ask { canSplitCell })
        editor.closeUndoGroup()
        editor.perform { splitCell() }
        assertEquals(listOf(200), editor.state.doc.child(0).child(0).child(0).columnWidths)
        editor.undo()
        assertEquals(merged, editor.state.doc)
        editor.undo()
        assertEquals(before, editor.state.doc)
    }

    @Test fun selectionAppliesToBothCornersAndClearingDoesNotDeleteTheTable() {
        val editor = editor()
        editor.perform { insertTable(2, 2, true) }
        editor.type("Mint")
        val last = TableMap(editor.state.doc.child(0)).cells.last() + 1
        editor.perform { selectCellsTo(last) }
        assertEquals(4, editor.state.selection.selectedCells.size)
        editor.perform { setCellColor("#64ae7040") }
        editor.perform { clearCells() }
        val table = editor.state.doc.child(0)
        assertTrue(table.isTable)
        assertEquals("", table.textContent)
        for (cell in table.content.children.flatMap { it.content.children }) {
            assertEquals("\"#64ae7040\"", cell.attrs["backgroundColor"].toString())
        }
        editor.perform { toggleHeader(HeaderPart.COLUMN) }
        assertTrue(editor.ask { tableOptions()!!.headerColumn })
    }

    @Test fun spreadsheetPasteKeepsBlanksGrowsTheGridAndUndoesTogether() {
        val editor = editor()
        assertFalse(editor.perform { pasteSpreadsheet("one\ttwo") })
        editor.perform { insertTable(1, 1, false) }
        val before = editor.state.doc
        editor.closeUndoGroup()
        assertTrue(editor.perform { pasteSpreadsheet("one\t\tthree\r\n\tfive\t\r\n") })
        val table = editor.state.doc.child(0)
        assertEquals(2, table.childCount)
        assertEquals(3, TableMap(table).width)
        assertEquals(listOf("one", "", "three", "", "five", ""),
            table.content.children.flatMap { it.content.children }.map { it.textContent })
        editor.undo()
        assertEquals(before, editor.state.doc)
    }
}
