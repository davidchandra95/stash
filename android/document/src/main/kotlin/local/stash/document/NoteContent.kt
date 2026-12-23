package local.stash.document

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject

/**
 * The stored form of a note's document. It is read as a JSON tree and not as fixed classes, so nodes,
 * marks and attributes this version does not know survive a save, with their order and number forms.
 */
object NoteContent {
    /** Fails when the text is not a JSON object. */
    fun read(text: String): JsonObject = Json.parseToJsonElement(text).jsonObject

    fun write(content: JsonObject): String = content.toString()
}
