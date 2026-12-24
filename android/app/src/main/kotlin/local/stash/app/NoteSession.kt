package local.stash.app

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import local.stash.document.Schema
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteScope

internal val Note.isBlank: Boolean get() = title.isEmpty() && content == Schema.notes.emptyDocument
internal fun LibraryState.readableNote(id: String) = note(id)?.takeUnless { it.isTrashed || it.isLinked }

/** A reading position, never a second copy of the note. */
internal data class Reading(val id: String, val scrollY: Int = 0)

internal data class NoteSession(
    val tab: Tab,
    val place: NoteScope,
    val searching: Boolean,
    val path: List<Reading>,
    val projectId: String? = null,
) {
    fun encode() = buildJsonObject {
        put("tab", tab.name)
        put("search", searching)
        if (projectId != null) put("project", projectId)
        when (place) {
            NoteScope.QuickAccess -> put("quick", true)
            is NoteScope.InNotebook -> put("notebook", place.id)
            else -> Unit
        }
        putJsonArray("path") {
            // Bound the saved history even when following links in a cycle.
            for (reading in path.takeLast(64)) addJsonObject {
                put("id", reading.id)
                put("y", reading.scrollY)
            }
        }
    }.toString()

    companion object {
        private fun JsonObject.field(key: String) = get(key) as? JsonPrimitive

        /** As in the phone prototype, skip pages that no longer exist, including ones in Trash. */
        fun read(raw: String, state: LibraryState): NoteSession? {
            val value = try { Json.parseToJsonElement(raw) as? JsonObject } catch (_: IllegalArgumentException) { null } ?: return null
            val path = (value["path"] as? JsonArray)?.mapNotNull { item ->
                val page = item as? JsonObject ?: return@mapNotNull null
                val id = page.field("id")?.content ?: return@mapNotNull null
                if (state.readableNote(id) == null) return@mapNotNull null
                Reading(id, page.field("y")?.intOrNull?.coerceAtLeast(0) ?: 0)
            }.orEmpty()
            if (path.isEmpty()) return null
            val tab = when (value.field("tab")?.content) {
                Tab.Notes.name -> Tab.Notes
                Tab.Tasks.name -> Tab.Tasks
                Tab.Habits.name -> Tab.Habits
                else -> Tab.Home
            }
            val notebook = state.notebook(value.field("notebook")?.content)
            val place = when {
                tab != Tab.Notes -> NoteScope.All
                notebook != null -> NoteScope.InNotebook(notebook.id)
                value.field("quick")?.booleanOrNull == true -> NoteScope.QuickAccess
                else -> NoteScope.All
            }
            return NoteSession(
                tab, place, value.field("search")?.booleanOrNull == true, path,
                state.project(value.field("project")?.content)?.id,
            )
        }
    }
}
