package local.stash.storage

import java.io.File
import java.time.Instant
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import local.stash.document.DocumentError
import local.stash.document.Node
import local.stash.document.plainText
import local.stash.model.newId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue

/** What differs between two notes: only names of the format, never any content. */
private fun differences(a: JsonElement, b: JsonElement, path: String, found: MutableMap<String, Int>) {
    fun count(kind: String) = found.merge(kind, 1, Int::plus)
    when {
        a == b -> Unit
        a is JsonObject && b is JsonObject -> {
            val type = a["type"].string ?: path
            for (key in a.keys + b.keys) {
                val old = a[key]
                val new = b[key]
                if (old != null && new != null) differences(old, new, "$type.$key", found) else count("$type.$key ${if (old == null) "added" else "removed"}")
            }
        }
        a is JsonArray && b is JsonArray && a.size == b.size -> a.zip(b).forEach { (old, new) -> differences(old, new, path, found) }
        else -> count("$path value")
    }
}

/** Runs on a private copy of a real library. It must never print any content. */
internal fun checkCopy(folder: File) = runBlocking {
    fun say(line: String) = println("Copy: $line")
    val zone = ZoneId.systemDefault()
    val start = System.nanoTime()
    val storage = Storage.open(folder, NoTokens, CoroutineScope(coroutineContext + SupervisorJob()))
    say("opened in ${(System.nanoTime() - start) / 1_000_000} ms")
    val progress = storage.library.state.notes.associate { it.id to it.progress }
    // Opening every note must not write any of them.
    val before = storage.library.state.notes.filter { !it.isLinked }
    for (note in before) {
        storage.load(note.id)
        storage.typed(note.id)
    }
    assertTrue(storage.save())
    storage.close()
    LibraryFile(folder, NoTokens).use { file ->
        val now = file.call("library")["notes"].list.associate { it.id to it["updated"].long }
        val written = before.count { now[it.id] != it.updated.toEpochMilli() }
        say("opened ${before.size} notes, which wrote $written of them")
        assertEquals(0, written)
    }

    LibraryFile(folder, NoTokens).use { file ->
        suspend fun content(id: String) = file.call("note", jsonOf("id" to id))["content"]!!
        val kinds = sortedMapOf<String, Int>()
        var notes = 0; var linked = 0; var unreadable = 0; var changed = 0; var saved = 0
        var words = 0; var withLinks = 0; var lists = 0; var tags = 0; var details = 0
        for (record in file.call("library")["notes"].list) {
            if (record["source"] != null) { linked++; continue }
            notes++
            val before = content(record.id)
            val node = try { Node.read(before) } catch (_: DocumentError) { unreadable++; continue }
            if (node.json != before) changed++
            differences(before, node.json, "", kinds)
            val text = record.text("text")
            if (node.plainText != text) {
                var hasLink = false
                node.descendants { child, _, _, _ -> hasLink = hasLink || child.type.name.endsWith("Reference"); true }
                fun String.letters() = filterNot { it.isWhitespace() || it == '\u00A0' }
                if (hasLink) withLinks++ else if (node.plainText.letters() == text.letters()) kinds.merge("text spacing", 1, Int::plus) else words++
            }
            val note = note(record, null)
            if (note.withContent(node).progress != progress[record.id]) lists++
            val input = jsonOf(
                "id" to note.id, "title" to note.title, "notebookIds" to note.notebookIds, "quickAccess" to note.isQuickAccess, "tags" to note.tags,
                "text" to node.plainText, "content" to node.json, "pinned" to note.isPinned, "trashed" to note.isTrashed, "status" to note.status?.id,
                "expectedRevision" to record.revision, "operationId" to newId(),
            )
            val reply = file.call("save_note", input)
            if (reply["tags"].strings.sorted() != note.tags.sorted()) tags++
            if (content(record.id) != before) saved++
            val again = file.call("note", jsonOf("id" to record.id))
            if (listOf("title", "notebookIds", "quickAccess", "pinned", "trashed", "status").any { again[it] != record[it] }) details++
        }
        say("$notes notes, $linked more in linked folders")
        say("unreadable $unreadable, changed by reading $changed, changed by saving $saved, other details $details")
        say("other words $words (and $withLinks other texts with note or task links), other checklist $lists, other tags $tags")
        kinds.forEach { (kind, count) -> say("  $count × $kind") }

        val projects = file.call("projects")
        val liveProjects = projects["projects"].list.filter { !it.isDeleted }
        val otherProjects = liveProjects.count { project(it).record(it as JsonObject, 0.0) != it }
        val live = projects["tasks"].list.filter { !it.isDeleted }
        val otherTasks = live.count { record -> task(record, zone)?.let { it.record(record as JsonObject, zone) != record } ?: false }
        val otherDates = live.count { record -> task(record, zone)?.let { shown(it.record(null, zone), zone).schedule != it.schedule } ?: false }
        say("${liveProjects.size} projects, $otherProjects changed. ${live.size} tasks, $otherTasks changed, $otherDates with other dates")
        val habits = file.call("habits")["habits"].list.filter { !it.isDeleted }
        val otherHabits = habits.count { habit(it)?.record(it as JsonObject, 0.0, Instant.now()) != it }
        say("${habits.size} habits, $otherHabits changed")

        // Fields that the format got later are filled in with their defaults, and text saved by older versions had
        // other spacing. The current app changes both too.
        val others = kinds.keys.filter { !it.endsWith(" added") && it != "text spacing" }
        assertEquals("", others.joinToString())
        assertEquals(0, unreadable + words + lists + tags + details + otherProjects + otherTasks + otherDates + otherHabits)
        assertEquals(changed, saved)
    }
}
