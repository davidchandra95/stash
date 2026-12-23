package local.stash.document

import org.junit.Assert.assertEquals
import org.junit.Test

/** Delete at the end of a list in a table cell must never reach another cell. */
class DeleteTest {
    private val list = """{"type":"mixedList","attrs":{"start":1},"content":[{"type":"mixedListItem","attrs":{"kind":"bullet"},"content":[${paragraph("Item")}]}]}"""
    private fun table(vararg rows: List<String>) = rows.joinToString(",", """{"type":"table","content":[""", "]}") { row ->
        row.joinToString(",", """{"type":"tableRow","content":[""", "]}") { """{"type":"tableCell","content":[$it]}""" }
    }
    /** Presses Delete right after "Item". Returns the note before and after. */
    private fun delete(vararg blocks: String): Pair<Node, Node> {
        val editor = NoteEditor(note(*blocks))
        var end = 0
        editor.state.doc.descendants { node, pos, _, _ ->
            if (node.text == "Item") end = pos + 4
            true
        }
        editor.select(end)
        val before = editor.state.doc
        editor.perform { press(EditorKey.DELETE) }
        editor.state.doc.check()
        return before to editor.state.doc
    }

    @Test fun keepsTheNextCell() {
        val next = paragraph("Next")
        for (blocks in listOf(
            arrayOf(table(listOf(list, next))),
            arrayOf(table(listOf(list, list))),
            arrayOf(table(listOf(list), listOf(next))),
            arrayOf(table(listOf(list)), table(listOf(next))),
            arrayOf(table(listOf(list)), paragraph("After")),
        )) {
            val (before, after) = delete(*blocks)
            assertEquals(before, after)
        }
    }
    @Test fun joinsAParagraphInTheSameCell() {
        val cell = "$list,${paragraph("Tail")}"
        for (rows in listOf(arrayOf(listOf(cell, paragraph("Next"))), arrayOf(listOf(cell), listOf(paragraph("Next"))))) {
            val (before, after) = delete(table(*rows)).let { it.first.child(0) to it.second.child(0) }
            assertEquals("No cells were joined", before.childCount to before.child(0).childCount, after.childCount to after.child(0).childCount)
            assertEquals("The paragraph joins the list", "ItemTail", after.child(0).child(0).child(0).textContent)
            assertEquals(before.textContent, after.textContent)
        }
    }
}
