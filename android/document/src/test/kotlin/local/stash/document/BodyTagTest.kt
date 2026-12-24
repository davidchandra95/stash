package local.stash.document

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class BodyTagTest {
    private fun NoteEditor.tagNames() = buildList {
        state.doc.descendants { node, _, _, _ ->
            for (mark in node.marks) if (mark.type.name == "bodyTag") add(mark.attrs["tag"].string)
            true
        }
    }

    @Test fun typingEndsATagWithoutChangingItsText() {
        val editor = NoteEditor(Schema.notes.emptyDocument)
        editor.type("See #Garden_Bed-1")
        assertTrue(editor.tagNames().isEmpty())
        editor.type(" next #Plans")
        assertEquals(listOf("garden_bed-1"), editor.tagNames())
        editor.press(EditorKey.ENTER)
        assertEquals(listOf("garden_bed-1", "plans"), editor.tagNames())
        assertEquals("See #Garden_Bed-1 next #Plans", editor.state.doc.child(0).textContent)
        editor.type("Continue")
        assertTrue(editor.state.doc.child(1).child(0).marks.isEmpty())
    }

    @Test fun onlyTypedWordsAreConfirmed() {
        val editor = NoteEditor(note(paragraph("#unmarked ")))
        editor.select(11)
        editor.type("abc#no #123 #word. https://example.com/#jump ")
        editor.perform { insertLinkedText("and #pasted text ") }
        editor.perform { toggleMark("code") }
        editor.type("#literal ")
        assertTrue(editor.tagNames().isEmpty())
    }

    @Test fun editAndUndoAcrossFormattingKeepOnlyCompleteTags() {
        val editor = NoteEditor(Schema.notes.emptyDocument)
        editor.type("#garden ")
        editor.select(3, 6)
        editor.perform { toggleMark("bold") }
        assertEquals(listOf("garden", "garden", "garden"), editor.tagNames())
        editor.closeUndoGroup()
        editor.select(4)
        editor.type("X")
        assertTrue(editor.tagNames().isEmpty())
        assertTrue(editor.undo())
        assertEquals(listOf("garden", "garden", "garden"), editor.tagNames())
        assertTrue(editor.redo())
        assertTrue(editor.tagNames().isEmpty())
    }
}
