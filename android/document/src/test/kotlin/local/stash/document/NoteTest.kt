package local.stash.document

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class NoteTest {
    @Test fun markdownPreferenceKeepsLiteralInputAndCanBeEnabledAgain() {
        val editor = NoteEditor(Schema.notes.emptyDocument)
        editor.markdownShortcuts = false
        editor.type("#", 1, 1)
        editor.type(" ", 2, 2)
        assertEquals("# ", editor.state.doc.textContent)
        assertEquals("paragraph", editor.state.doc.child(0).type.name)
        editor.markdownShortcuts = true
        editor.type(" ", 2, 3)
        assertEquals("heading", editor.state.doc.child(0).type.name)
    }

    @Test fun duplicatedDrawingsHaveIndependentIds() {
        val doc = note("""{"type":"drawing","attrs":{"id":"old","data":"sample"}}""")
        val copy = doc.duplicated()
        assertEquals("old", doc.child(0).attrs["id"].string)
        assertTrue(copy.child(0).attrs["id"].string !in listOf(null, "old"))
        assertEquals("sample", copy.child(0).attrs["data"].string)
    }

    @Test fun keepsEveryNote() {
        val docs = listOf("edits.json", "typing.json", "tables.json").flatMap { fixture(it) }.map { it["doc"]!! }
        assertTrue(docs.size > 400)
        for (doc in docs) {
            val node = Node.read(doc)
            assertEquals(node, Node.read(Json.parseToJsonElement(node.json.toString())))
        }
    }
    @Test fun keepsAttributesItDoesNotKnow() {
        val attrs = Node.read(Json.parseToJsonElement("""{"type":"paragraph","attrs":{"future":{"z":1.0,"a":null}}}""")).json["attrs"]
        assertEquals("""{"z":1,"a":null}""", attrs["future"].toString())
    }
    @Test fun refusesWhatItCannotKeep() {
        assertRefused { note("""{"type":"hologram"}""") }
        val glow = """{"type":"paragraph","content":[{"type":"text","text":"a","marks":[{"type":"glow"}]}]}"""
        assertRefused { note(glow) }
    }
    /** Compares with text recorded by `fixtures/editor/text.fixtures.ts`. */
    @Test fun givesTheSamePlainText() {
        val cases = fixture("text.json")
        assertTrue(cases.size > 20)
        for (case in cases) assertEquals(case["text"].string, Node.read(case["doc"]!!).plainText)
    }

    @Test fun deletesOneVisibleCharacter() {
        for (character in listOf("a", "e\u0301", "🙂", "👨‍👩‍👧", "🇮🇩", "👍🏽")) {
            val editor = NoteEditor(note(paragraph("x$character")))
            editor.select(2 + character.length)
            editor.perform { deleteCharacter(-1) }
            assertEquals("x", editor.state.doc.textContent)
        }
    }
    @Test fun groupsTypingIntoOneUndo() {
        val editor = NoteEditor(note("""{"type":"paragraph"}"""))
        "ab".forEachIndexed { index, letter -> editor.type("$letter", index + 1, index + 1, time = 1000L + index * 100) }
        editor.type("c", 3, 3, time = 5000)
        assertTrue(editor.undo())
        assertEquals("ab", editor.state.doc.textContent)
        assertTrue(editor.undo())
        assertEquals("", editor.state.doc.textContent)
        assertFalse(editor.canUndo)
        assertTrue(editor.redo() && editor.redo())
        assertEquals("abc", editor.state.doc.textContent)
    }
    @Test fun leavesTheNoteAloneWhenAnEditFails() {
        val editor = NoteEditor(note(paragraph("Safe")))
        val before = editor.state
        assertRefused {
            editor.perform {
                insertText("Lost")
                invalidEdit("Stopped partway")
            }
        }
        assertSame(before, editor.state)
        assertFalse(editor.canUndo)
    }
    @Test fun bringsBackWhatAShortcutReplaced() {
        val editor = NoteEditor(note("""{"type":"paragraph"}""", paragraph("Next")))
        editor.type("- ")
        assertEquals(ListKind.BULLET, editor.state.listKind)
        editor.press(EditorKey.BACKSPACE)
        assertEquals("- Next", editor.state.doc.textContent)
    }
}
