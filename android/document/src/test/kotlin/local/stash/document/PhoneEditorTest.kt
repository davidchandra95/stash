package local.stash.document

import org.junit.Assert.*
import org.junit.Test

class PhoneEditorTest {
    private fun query(text: String): EditorQuery? {
        val editor = NoteEditor(note(paragraph(text)))
        editor.select(text.length + 1)
        return editor.state.editorQuery
    }

    @Test fun queriesRespectWordBoundaries() {
        assertEquals(EditorQuery(5, 9, "fer", true), query("Ask @fer"))
        assertEquals("garden work", query("(@garden work")?.text)
        assertNull(query("mail@example.org"))
        assertNull(query("https://example.org/path"))
        assertNull(query("A@B"))
        assertEquals(EditorQuery(4, 10, "table", false), query("Do /table"))
        assertNull(query("@" + "a".repeat(61)))
    }

    @Test fun replacingAQueryIsOneUndoAndLeavesTheRestOfTheLine() {
        val editor = NoteEditor(note(paragraph("See @fer today")))
        editor.select(9)
        val query = editor.state.editorQuery!!
        editor.perform { clearQuery(query); insertTaskLink("t", "Water ferns") }
        val line = editor.state.doc.child(0)
        assertEquals("See ", line.child(0).text)
        assertEquals("t", line.child(1).attrs["taskId"].string)
        assertEquals(" today", line.child(2).text)
        assertTrue(editor.undo())
        assertEquals("See @fer today", editor.state.doc.textContent)
    }

    @Test fun commandsDoNotOpenInCode() {
        val editor = NoteEditor(note(paragraph("/task")))
        editor.select(6)
        editor.perform { setBlock("codeBlock") }
        assertNull(editor.state.editorQuery)
    }

    @Test fun formattedPastePreservesSurroundingTextAndLinks() {
        val editor = NoteEditor(note(paragraph("a z")))
        editor.select(3)
        val slice = htmlSlice("""<p><b>Green</b> <a href="https://example.org"><i>leaf</i></a></p>""")!!
        editor.perform { paste(slice) }
        val doc = editor.state.doc
        doc.check()
        assertEquals("a Green leafz", doc.child(0).textContent)
        assertEquals("bold", doc.child(0).child(1).marks.single().type.name)
        assertEquals(setOf("link", "italic"), doc.child(0).child(3).marks.map { it.type.name }.toSet())
        assertTrue(editor.undo())
        assertEquals("a z", editor.state.doc.textContent)
    }

    @Test fun pasteBlocksTablesAndLists() {
        val editor = NoteEditor(Schema.notes.emptyDocument)
        val html = """<h3>Plan</h3><ol start="3"><li>One<li>Two</ol>
            <table><tr><th>Kind</th><th>Count</th></tr><tr><td>Fern</td><td>2</td></tr></table>"""
        editor.perform { paste(htmlSlice(html)!!) }
        val doc = editor.state.doc
        doc.check()
        assertEquals(3, doc.child(0).attrs["level"].int)
        assertEquals(3, doc.child(1).listStart)
        assertEquals("tableHeader", doc.child(2).child(0).child(0).type.name)
        assertEquals("2", doc.child(2).child(1).child(1).textContent)
    }

    @Test fun externalHtmlDoesNotLoadRemoteResources() {
        val html = """<script>hidden()</script><a href="javascript:alert(1)">Title</a><img src="https://example.org/a" alt=" garden">"""
        val slice = htmlSlice(html)!!
        assertEquals("Title garden", slice.content.child(0).textContent)
        assertTrue(slice.content.child(0).child(0).marks.isEmpty())
    }

    @Test fun preserveBlankLinesFromOtherApps() {
        val editor = NoteEditor(Schema.notes.emptyDocument)
        editor.perform { insertPlainText("a\r\n\r\nb") }
        assertEquals(listOf("a", "", "b"), editor.state.doc.content.children.map { it.textContent })
    }

    @Test fun appendQuoteKeepsExistingNotesAndPageLink() {
        val editor = NoteEditor(note(paragraph("First")))
        val href = "upnote2://pdf/v1/test?page=2"
        editor.perform { appendQuote("Text\nMore", "Page 2", href) }
        val doc = editor.state.doc
        doc.check()
        assertEquals("First", doc.child(0).textContent)
        assertEquals("blockquote", doc.child(1).type.name)
        assertEquals(href, doc.child(1).child(2).child(0).marks.single().attrs["href"].string)
        assertEquals("", doc.child(2).textContent)
        assertTrue(editor.undo())
        assertEquals("First", editor.state.doc.textContent)
    }
}
