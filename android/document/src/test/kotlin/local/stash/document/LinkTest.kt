package local.stash.document

import java.io.File
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LinkTest {
    private fun text(text: String, vararg marks: String) =
        """{"type":"text","text":"$text","marks":[${marks.joinToString(",") { if (it.startsWith("{")) it else """{"type":"$it"}""" }}]}"""
    private fun link(href: String) = """{"type":"link","attrs":{"href":"$href"}}"""
    private fun p(vararg inline: String) = """{"type":"paragraph","content":[${inline.joinToString(",")}]}"""
    private val reference = """{"type":"noteReference","attrs":{"noteId":"n1","fallbackTitle":"Old"}}"""
    private fun NoteEditor.links(): List<String> = buildList {
        state.doc.descendants { node, _, _, _ ->
            node.marks.firstOrNull { it.type.name == "link" }?.let { add("${node.text} > ${it.attrs["href"].string}") }
            true
        }
    }

    /** Thousands of words, each as the current app links it when a space is typed after it. */
    @Test fun findsTheSameAddresses() {
        val cases = Json.parseToJsonElement(File(System.getProperty("stash.fixtures"), "editor/links.json").readText())
        val wrong = ArrayList<String>()
        for (case in cases["links"].array!!) {
            val (word, from, to, href) = case.array!!
            val found = Address.find(word.string!!)
            if (found == null || found.from != from.int || found.to != to.int || found.href != href.string) wrong += "$case found ${found?.from}-${found?.to} ${found?.href}"
        }
        for (case in cases["text"].array!!) Address.find(case.string!!)?.let { wrong += "$case became ${it.href}" }
        assertEquals("", wrong.take(20).joinToString("\n"))
        assertTrue(cases["links"].array!!.size > 100)
    }
    @Test fun linksWhileTyping() {
        val editor = NoteEditor(note(p(text("See "))))
        editor.select(5)
        editor.type("(https://example.com/a).")
        assertEquals(emptyList<String>(), editor.links())
        editor.press(EditorKey.ENTER)
        assertEquals(listOf("https://example.com/a > https://example.com/a"), editor.links())
        editor.type("notes.md and stash.app ")
        assertEquals("stash.app > http://stash.app", editor.links().last())
    }
    @Test fun linksPastedText() {
        val editor = NoteEditor(note(p(text("Read the plan"))))
        editor.select(6, 14)
        assertTrue(editor.perform { linkSelection(" https://example.com ") })
        assertEquals(listOf("the plan > https://example.com"), editor.links())
        editor.select(14)
        editor.press(EditorKey.ENTER)
        editor.perform { insertLinkedText("x\nsee www.example.com, or notes.app and me@example.com") }
        assertEquals(listOf("the plan > https://example.com", "me@example.com > mailto:me@example.com"), editor.links())
        editor.press(EditorKey.ENTER)
        editor.perform { insertLinkedText("Go https://a.example/b. end") }
        assertEquals("https://a.example/b > https://a.example/b", editor.links().last())
    }
    @Test fun changesALink() {
        val editor = NoteEditor(note(p(text("Go "), text("he", link("https://a.example")), text("re", "bold", link("https://a.example")), text(" now"))))
        editor.select(5)
        val target = editor.state.linkTarget!!
        assertEquals(listOf(4, 8, "here", "https://a.example", true), listOf(target.from, target.to, target.text, target.href, target.isText))
        editor.perform { setLink(target, "here", "https://b.example") }
        assertEquals(listOf("he > https://b.example", "re > https://b.example"), editor.links())
        editor.perform { setLink(editor.state.linkTarget!!, "there", "https://b.example") }
        assertEquals(listOf("there > https://b.example"), editor.links())
        assertEquals("Go there now", editor.state.doc.textContent)
        editor.select(5)
        editor.perform { removeLink(editor.state.linkTarget!!) }
        assertEquals(emptyList<String>(), editor.links())
        editor.undo()
        assertEquals(listOf("there > https://b.example"), editor.links())
    }
    @Test fun addsALink() {
        val editor = NoteEditor(note(p(text("Go "))))
        editor.select(4)
        assertNull(editor.state.linkTarget!!.href)
        editor.perform { setLink(editor.state.linkTarget!!, "", "https://a.example") }
        assertEquals(listOf("https://a.example > https://a.example"), editor.links())
        val picture = NoteEditor(note(p(text("a"), """{"type":"image"}""")))
        picture.select(1, 3)
        assertFalse(picture.state.linkTarget!!.isText)
        picture.perform { setLink(picture.state.linkTarget!!, "other", "https://a.example") }
        assertEquals("a", picture.state.doc.textContent)
        editor.type(" more")
        assertEquals("https://a.example > https://a.example", editor.links().single())
        val code = NoteEditor(note("""{"type":"codeBlock"}"""))
        code.select(1)
        assertNull(code.state.linkTarget)
    }
    @Test fun completesTypedAddresses() {
        assertEquals("https://example.com/a", linkAddress(" example.com/a "))
        assertEquals("http://example.com", linkAddress("http://example.com"))
        assertEquals("mailto:me@example.com", linkAddress("me@example.com"))
        assertEquals("upnote2://note/n1", linkAddress("upnote2://note/n1"))
        for (bad in listOf("", "hello", "javascript:alert(1)", "file:///etc/hosts", "https://", "upnote2://note/a b")) assertNull(bad, linkAddress(bad))
    }

    private fun query(block: String, at: Int? = null): String? {
        val editor = NoteEditor(note(block))
        editor.select(at ?: (1 + editor.state.doc.child(0).content.size))
        return editor.state.linkQuery?.text
    }
    @Test fun seesWhereANoteLinkIsTyped() {
        assertEquals("gard", query(p(text("Read [[gard"))))
        assertEquals("Garden plan", query(p(text("Read [[Garden plan]]"))))
        assertEquals("", query(p(text("[["))))
        assertNull(query(p(text("[[one]] two"))))
        assertNull(query(p(text("""\\[[no"""))))
        assertEquals("yes", query(p(text("""\\\\[[yes"""))))
        assertNull(query(p(text("[[no", "code"))))
        assertNull(query("""{"type":"codeBlock","content":[${text("[[no")}]}"""))
        assertEquals("a", query(p(reference, text("[[a"))))
        assertEquals("ga", query(p(text("[[garden")), at = 5))
    }
    @Test fun insertsANoteLink() {
        val editor = NoteEditor(note(p(text("Read [[gard]] now"))))
        editor.select(12)
        val query = editor.state.linkQuery!!
        assertTrue(editor.perform { insertNoteLink("n2", "Garden", query.from, query.to) })
        val line = editor.state.doc.child(0).content.children
        assertEquals(listOf("Read ", "Garden", " now"), line.map { it.text ?: it.attrs["fallbackTitle"].string })
        assertEquals(7, editor.state.selection.from)
        assertFalse(editor.perform { insertNoteLink("no/such", "", 1, 1) })
        assertEquals("abc-1", noteInLink("upnote2://note/abc-1#top"))
        assertNull(noteInLink("upnote2://note/a b"))
        assertNull(noteInLink("https://a.b"))
    }
    @Test fun onlyBracketCompletionConsumesClosingBrackets() {
        val editor = NoteEditor(note(p(text("Read ]] now"))))
        assertTrue(editor.perform { insertNoteLink("n2", "Garden", 6, 6) })
        assertEquals("]] now", editor.state.doc.child(0).child(2).text)
    }
}
