package local.stash.app

import java.time.Instant
import java.time.ZoneOffset
import kotlinx.serialization.json.Json
import local.stash.document.Node
import local.stash.document.Schema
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
