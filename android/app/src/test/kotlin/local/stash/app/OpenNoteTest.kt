package local.stash.app

import java.time.Instant
import java.time.ZoneOffset
import kotlinx.serialization.json.Json
import local.stash.document.Node
import local.stash.document.Schema
import local.stash.document.editorQuery
import local.stash.model.Note
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class OpenNoteTest {
    private var typed = 0
    private fun open(content: String, title: String = "Old"): Pair<OpenNote, Node> {
        val node = Node.read(Json.parseToJsonElement("""{"type":"doc","content":[$content]}"""), Schema.notes)
        return OpenNote(Note(title = title, updated = Instant.EPOCH).withContent(node), isNew = false) { typed++ } to node
    }

    /** The editor adds a last line after this heading. Only reading the note must not save that. */
    @Test fun readingChangesNothing() {
        val (open, node) = open("""{"type":"heading","attrs":{"level":2}}""")
        assertNotSame(node, open.editor.state.doc)
        open.updated()
        open.rename("Old")
        assertFalse(open.isChanged)
        assertSame(node, open.content)
        assertEquals(0, typed)
    }
    /** A new title leaves the text as it is stored. */
    @Test fun renamingKeepsTheText() {
        val (open, node) = open("""{"type":"heading","attrs":{"level":2}}""")
        open.rename("New")
        assertTrue(open.isChanged)
        assertSame(node, open.content)
        assertEquals(1, typed)
    }
    @Test fun typingIsReportedOnce() {
        val (open, _) = open("""{"type":"paragraph"}""")
        open.editor.type("a", 1, 1)
        open.updated()
        open.updated()
        assertTrue(open.isChanged)
        assertEquals("a", open.content.textContent)
        assertEquals(1, typed)
    }
    @Test fun closingNotePickerKeepsTextSelectionAndHistory() {
        val (open, _) = open("""{"type":"paragraph","content":[{"type":"text","text":"Read this"}]}""")
        open.editor.select(6, 10)
        val selection = open.editor.state.selection
        assertTrue(open.beginNoteLink())
        assertTrue(open.finishNoteLink(null))
        open.updated()
        assertFalse(open.isChanged)
        assertFalse(open.editor.canUndo)
        assertEquals(selection, open.editor.state.selection)
        assertEquals(0, typed)
    }
    @Test fun pickerReplacesOnlyTheSavedRangeInOneUndoStep() {
        val (open, _) = open("""{"type":"paragraph","content":[{"type":"text","text":"Read this]]"}]}""")
        open.editor.select(6, 10)
        assertTrue(open.beginNoteLink())
        open.editor.select(1)
        val target = Note(id = "garden", title = "Garden", updated = Instant.EPOCH)
        assertTrue(open.finishNoteLink(target))
        assertFalse(open.finishNoteLink(target))
        val line = open.content.child(0)
        assertEquals("Read ", line.child(0).text)
        assertEquals("noteReference", line.child(1).type.name)
        assertEquals("]]", line.child(2).text)
        assertEquals(7, open.editor.state.selection.from)
        open.editor.undo()
        assertEquals("Read this]]", open.content.textContent)
        assertFalse(open.editor.canUndo)
    }
    @Test fun pickedTitleIsSeparatedFromWordsWithoutDoublingSpaces() {
        val (open, _) = open("""{"type":"paragraph","content":[{"type":"text","text":"Check today"}]}""")
        open.editor.select(6)
        assertTrue(open.beginNoteLink())
        assertTrue(open.finishNoteLink(Note(id = "garden", title = "Garden", updated = Instant.EPOCH)))
        val line = open.content.child(0)
        assertEquals(listOf("Check ", null, " today"), line.content.children.map { it.text })
        open.editor.undo()
        assertEquals("Check today", open.content.textContent)
    }
    @Test fun linkCommandIsReplacedOnlyAfterChoosingANote() {
        val (open, _) = open("""{"type":"paragraph","content":[{"type":"text","text":"See /link"}]}""")
        open.editor.select(10)
        val query = checkNotNull(open.editor.state.editorQuery)
        assertTrue(open.beginNoteLink(query))
        assertTrue(open.finishNoteLink(null))
        assertEquals("See /link", open.content.textContent)
        assertTrue(open.beginNoteLink(query))
        assertTrue(open.finishNoteLink(Note(id = "n", title = "Plans", updated = Instant.EPOCH)))
        assertEquals("See ", open.content.child(0).child(0).text)
        assertEquals("noteReference", open.content.child(0).child(1).type.name)
        open.editor.undo()
        assertEquals("See /link", open.content.textContent)
    }
    @Test fun aNotePickerDoesNotReplaceNewerTextOrCrossParagraphs() {
        val (open, _) = open("""{"type":"paragraph"},{"type":"paragraph"},{"type":"codeBlock"}""")
        open.editor.select(1, 3)
        assertFalse(open.beginNoteLink())
        open.editor.select(5)
        assertFalse(open.beginNoteLink())
        open.editor.select(1)
        assertTrue(open.beginNoteLink())
        open.editor.type("New", 1, 1)
        assertFalse(open.finishNoteLink(Note(id = "else", title = "Else", updated = Instant.EPOCH)))
        assertEquals("New", open.content.textContent)
    }
    @Test fun saysWhen() {
        val now = Instant.parse("2026-12-23T10:00:00Z")
        fun said(time: String) = ago(Instant.parse(time), now, ZoneOffset.UTC)
        assertEquals("Just now", said("2026-12-23T09:59:30Z"))
        assertEquals("5 min ago", said("2026-12-23T09:55:00Z"))
        assertEquals("9 hr ago", said("2026-12-23T00:30:00Z"))
        assertEquals("Yesterday", said("2026-12-22T23:30:00Z"))
        assertEquals("1 Dec", said("2026-12-01T10:00:00Z"))
        assertEquals("1 Dec 2025", said("2025-12-01T10:00:00Z"))
    }
}
