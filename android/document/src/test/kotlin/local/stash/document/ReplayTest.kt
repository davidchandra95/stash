package local.stash.document

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Replays edits recorded from the TipTap editor and compares every result.
 *
 * Set `STASH_FIXTURE`, `STASH_TYPING_FIXTURE` or `STASH_TABLES_FIXTURE` to replay a larger
 * recording made with `fixtures/editor/edits.fixtures.ts`.
 */
class ReplayTest {
    @Test fun matchesTheCurrentEditor() = replay("edits.json", "STASH_FIXTURE")
    @Test fun matchesTypedShortcuts() = replay("typing.json", "STASH_TYPING_FIXTURE")
    @Test fun matchesTableEdits() = replay("tables.json", "STASH_TABLES_FIXTURE")
    /** Skip desktop tag confirmations here. BodyTagTest checks tagging with the phone keyboard. */
    @Test fun matchesAutomaticLinks() = replay("words.json", "STASH_WORDS_FIXTURE") { "bodyTag" !in "$it" }

    private class Failure(var count: Int, var example: String)

    private fun replay(file: String, override: String, isWanted: (JsonElement) -> Boolean = { true }) {
        val cases = (System.getenv(override)?.let { Json.parseToJsonElement(File(it).readText()).array!! } ?: fixture(file)).filter(isWanted)
        var edits = 0
        val failures = HashMap<String, Failure>()
        for ((index, item) in cases.withIndex()) {
            var operation = "open"
            try {
                val editor = NoteEditor(Node.read(item["doc"]!!))
                for (step in item["steps"].array!!) {
                    val selection = step["select"]
                    if (selection != null) {
                        editor.select(selection(selection, editor.state.doc))
                        continue
                    }
                    operation = step["op"].string!!
                    val before = editor.state
                    editor.closeUndoGroup()
                    if (operation == "paste") {
                        val slice = Slice.read(step["slice"]!!)
                        editor.perform { paste(slice) }
                    } else {
                        run(operation, editor)
                    }
                    edits++
                    val expected = step["doc"]?.let { Node.read(it) } ?: before.doc
                    val sameDoc = editor.state.doc == expected
                    if (!sameDoc || editor.state.selection.toString() != describe(step["selection"]!!)) {
                        throw AssertionError(
                            """${if (sameDoc) "selection" else "document"} differs
                            |before   ${outline(before.doc)} ${before.selection}
                            |expected ${outline(expected)} ${describe(step["selection"]!!)}
                            |actual   ${outline(editor.state.doc)} ${editor.state.selection}""".trimMargin(),
                        )
                    }
                    editor.state.doc.check()
                }
            } catch (error: Throwable) {
                val message = "$error"
                val failure = failures.getOrPut("$operation: ${message.lineSequence().first()}") { Failure(0, "") }
                failure.count++
                // Keep the shortest example. It is the easiest to read.
                val example = "case $index\n$message\n${if (error is AssertionError) "" else error.stackTrace.take(6).joinToString("\n")}"
                if (failure.example.isEmpty() || example.length < failure.example.length) failure.example = example
            }
        }
        println("Replayed $file: $edits edits in ${cases.size} notes")
        assertTrue("$file is empty", edits > 0)
        val report = failures.entries.sortedByDescending { it.value.count }
            .joinToString("\n\n") { "${it.value.count}× ${it.key}\n${it.value.example}" }
        assertEquals("", report)
    }

    private fun run(operation: String, editor: NoteEditor) {
        if (operation.startsWith("key:")) {
            val selection = editor.state.selection
            editor.type(operation.drop(4), selection.from, selection.to)
            return
        }
        when (operation) {
            "enter" -> editor.press(EditorKey.ENTER)
            "backspace" -> if (!editor.press(EditorKey.BACKSPACE)) editor.perform { deleteCharacter(-1) }
            "undo" -> editor.undo()
            "redo" -> editor.redo()
            else -> editor.perform {
                when (operation) {
                    "delete" -> press(EditorKey.DELETE) || deleteCharacter(1)
                    "tab" -> press(EditorKey.TAB)
                    "shiftTab" -> press(EditorKey.SHIFT_TAB)
                    "shiftEnter" -> press(EditorKey.SHIFT_ENTER)
                    "type" -> { insertText("zed"); true }
                    "bullet" -> toggleListKind(ListKind.BULLET)
                    "number" -> toggleListKind(ListKind.NUMBER)
                    "task" -> toggleListKind(ListKind.TASK)
                    "heading1" -> toggleHeading(1)
                    "heading2" -> toggleHeading(2)
                    "paragraph" -> setBlock("paragraph")
                    "quote" -> toggleQuote()
                    "bold", "italic", "code" -> toggleMark(operation)
                    "rowBefore" -> addRow(after = false)
                    "rowAfter" -> addRow(after = true)
                    "columnBefore" -> addColumn(after = false)
                    "columnAfter" -> addColumn(after = true)
                    "deleteRow" -> deleteRow()
                    "deleteColumn" -> deleteColumn()
                    "deleteTable" -> deleteTable()
                    "mergeCells" -> mergeCells()
                    "splitCell" -> splitCell()
                    "headerRow" -> toggleHeader(HeaderPart.ROW)
                    "headerColumn" -> toggleHeader(HeaderPart.COLUMN)
                    "headerCell" -> toggleHeader(HeaderPart.CELL)
                    "cellColor" -> setCellColor("#ddeeff")
                    "insertTable" -> insertTable(rows = 2, columns = 3, headerRow = true)
                    else -> error("Unknown operation $operation")
                }
            }
        }
    }

    private fun selection(json: JsonElement, doc: Node): Selection {
        if (json["all"] != null) return Selection.all(doc)
        json["anchorCell"].int?.let { return Selection.cells(doc, it, json["headCell"].int!!) }
        json["node"].int?.let { return Selection.node(doc, it) }
        return Selection.text(doc, json["anchor"].int!!, json["head"].int!!)
    }
    private fun describe(json: JsonElement) = when {
        json["all"] != null -> "all"
        json["anchorCell"] != null -> "cells ${json["anchorCell"].int}-${json["headCell"].int}"
        json["node"] != null -> "node ${json["node"].int}"
        else -> "${json["anchor"].int}-${json["head"].int}"
    }
    private fun outline(node: Node): String {
        if (node.text != null) return "\"${node.text}\"" + node.marks.joinToString(",") { it.type.name }.let { if (it.isEmpty()) "" else "{$it}" }
        val attrs = node.attrs.filterValues { "$it" !in setOf("null", "false", "1") }
        return node.type.name + (if (attrs.isEmpty()) "" else "$attrs") + node.content.children.joinToString(" ", "(", ")") { outline(it) }
    }
}
