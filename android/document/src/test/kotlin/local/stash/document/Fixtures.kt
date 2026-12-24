package local.stash.document

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement

/** Cases in `fixtures/editor`, recorded from the current editor and shared with the Mac app. */
internal fun fixture(name: String): List<JsonElement> =
    Json.parseToJsonElement(File(System.getProperty("stash.fixtures"), "editor/$name").readText()).array!!

internal fun note(vararg blocks: String) =
    Node.read(Json.parseToJsonElement("""{"type":"doc","content":[${blocks.joinToString(",")}]}"""))
internal fun paragraph(text: String) = """{"type":"paragraph","content":[{"type":"text","text":"$text"}]}"""
internal fun NoteEditor.type(text: String) = text.forEach { type(it.toString(), state.selection.from, state.selection.to) }
internal fun assertRefused(edit: () -> Unit) {
    try { edit() } catch (_: DocumentError) { return }
    throw AssertionError("Nothing was refused")
}
