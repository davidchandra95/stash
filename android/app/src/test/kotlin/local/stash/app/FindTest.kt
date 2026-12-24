package local.stash.app

import kotlinx.serialization.json.Json
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.headings
import local.stash.editor.Marker
import local.stash.editor.NativeEdit
import local.stash.editor.apply
import local.stash.editor.FindText
import local.stash.editor.Projection
import local.stash.editor.findMatches
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FindTest {
    private fun field(blocks: String, base: Int = 0, labels: Map<Int, String> = emptyMap()): FindText {
        val doc = Node.read(Json.parseToJsonElement("""{"type":"doc","content":[$blocks]}"""))
        return FindText(Projection(doc), base, labels)
    }
    private fun paragraph(value: String) = """{"type":"paragraph","content":[{"type":"text","text":"$value"}]}"""

    @Test fun literalOverlapsAndOffsets() {
        val fields = listOf(field(paragraph("🍌 Banana. BANANA")))
        assertEquals(listOf(4, 6, 12, 14), findMatches(fields, "ana").map { it.from })
        assertEquals(9, findMatches(fields, ".").single().from)
        assertTrue(findMatches(fields, "").isEmpty())
        assertTrue(findMatches(fields, "absent").isEmpty())
    }

    @Test fun stylesDoNotBreakWordsButPicturesAndParagraphsDo() {
        val field = field("""{"type":"paragraph","content":[{"type":"text","text":"gar"},
            {"type":"text","text":"den","marks":[{"type":"bold"}]},
            {"type":"text","text":"gar"},{"type":"image"},{"type":"text","text":"dengar"}]},
            ${paragraph("den")}""")
        val match = findMatches(listOf(field), "garden").single()
        assertEquals(0, match.from)
        assertEquals(6, match.to)
    }

    private fun heading(title: String) =
        """{"type":"heading","attrs":{"level":2,"numbered":true},"content":[{"type":"text","text":"$title"}]}"""

    @Test fun closedSectionsAndFoldsKeepOriginalDocumentPositionsWhenSearching() {
        val section = """{"type":"collapsible","attrs":{"collapsed":true},"content":[
            {"type":"collapsibleHeader","content":[${paragraph("Title")}]},
            {"type":"collapsibleBody","content":[${paragraph("Hidden")}]}]}"""
        val doc = field("$section,${heading("A")},${paragraph("Hidden")},${heading("B")},${paragraph("Last")}").projection.container
        val (a, b) = doc.headings()
        val closed = Projection(doc, folded = setOf(a.pos))
        assertEquals("Title\nA\nB\nLast", closed.allText())
        assertEquals(b.pos + 1, closed.doc(closed.allText().indexOf("B")))
        assertEquals(Marker.Heading(2, false, true), closed.blocks[2].style.marker)
        val preview = Projection(doc, folded = setOf(a.pos), preview = true)
        val results = findMatches(listOf(FindText(preview, 0)), "hidden")
        assertEquals(listOf(doc.child(0).child(0).nodeSize + 3, a.from + 1), results.map { it.position })
        assertEquals("Title\nA\nB\nLast", Projection(doc, folded = setOf(a.pos)).allText())
    }

    @Test fun keyboardCannotReplaceHiddenTextAcrossAFold() {
        val doc = field("${heading("A")},${paragraph("Keep")},${heading("B")},${paragraph("Tail")}").projection.container
        val editor = NoteEditor(doc)
        editor.toggleFold(0)
        val shown = Projection(doc, folded = editor.folds.positions)
        editor.apply(NativeEdit(0, 3, "Replacement"), shown, 0, 1L)
        assertEquals(doc, editor.state.doc)
        assertTrue(editor.folds.positions.isEmpty())
    }

    @Test fun tableCellsAndLinkLabelsFollowReadingOrder() {
        val cell = """{"type":"tableCell","content":[${paragraph("Pear")}]}"""
        val table = """{"type":"table","content":[{"type":"tableRow","content":[$cell]}]}"""
        val link = """{"type":"paragraph","content":[{"type":"noteReference","attrs":{"noteId":"n"}}]}"""
        val main = field("$link,$table,${paragraph("pears")}", labels = mapOf(0 to "Pear tree"))
        val fields = listOf(main, field(paragraph("Pear"), base = 6))
        val results = findMatches(fields, "pear")
        assertEquals(listOf(0, 1, 0), results.map { it.field })
        assertEquals(1, results.first().to)
    }
}
