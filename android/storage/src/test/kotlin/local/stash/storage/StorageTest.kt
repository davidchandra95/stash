package local.stash.storage

import java.io.File
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import local.stash.document.Node
import local.stash.model.CheckIn
import local.stash.model.Habit
import local.stash.model.Library
import local.stash.model.Notebook
import local.stash.model.NoteStatus
import local.stash.model.Priority
import local.stash.model.Project
import local.stash.model.Schedule
import local.stash.model.TaskItem
import local.stash.model.TaskRepeat
import local.stash.model.Tint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

internal object NoTokens : TokenStore {
    override fun save(device: String, token: String) = error("No tokens in this test")
    override fun load(device: String): String = error("No tokens in this test")
}
internal fun document(vararg texts: String) = Node.read(
    jsonOf("type" to "doc", "content" to texts.map { jsonOf("type" to "paragraph", "content" to listOf(jsonOf("type" to "text", "text" to it))) }),
)

/** Saves to real library folders and opens them again. */
class StorageTest {
    @get:Rule val temporary = TemporaryFolder()
    private val folder get() = temporary.root
    private val day = LocalDate.of(2026, 12, 23)
    private val now = Instant.parse("2026-12-23T08:00:00Z")
    private val zone = ZoneId.systemDefault()

    /** Opens the folder as a fresh start of the app would. */
    private fun opened(saves: Boolean = true, use: suspend (Storage) -> Unit) = runBlocking {
        val storage = Storage.open(folder, NoTokens, CoroutineScope(coroutineContext + SupervisorJob()))
        try {
            use(storage)
            if (saves) assertTrue(storage.problems.value.toString(), storage.save())
        } finally {
            storage.close()
        }
    }
    private fun <T> file(use: suspend (LibraryFile) -> T): T = LibraryFile(folder, NoTokens).use { runBlocking { use(it) } }
    private val Storage.state get() = library.state

    @Test fun keepsEverything() {
        val tag = jsonOf("type" to "text", "text" to "#trip", "marks" to listOf(jsonOf("type" to "bodyTag", "attrs" to jsonOf("tag" to "trip"))))
        val tagged = jsonOf("type" to "paragraph", "content" to listOf(tag, jsonOf("type" to "text", "text" to " list")))
        val content = Node.read(jsonOf("type" to "doc", "content" to document("Pack the tent").json["content"].list + tagged))
        val home = Notebook(name = "Home", tint = Tint.TEAL)
        val beds = Notebook(name = "Beds", tint = Tint.LIME, parentId = home.id)
        val project = Project(name = "Garden", tint = Tint.VIOLET, details = "Beds and paths", start = day, end = day.plusDays(30), notebookId = home.id)
        val timed = TaskItem(
            "timed", "Water", projectId = project.id, priority = Priority.HIGH, tags = listOf("garden"), created = now,
            schedule = Schedule.of(day, LocalTime.of(22, 30), LocalTime.of(0, 15), TaskRepeat(TaskRepeat.Unit.WEEK, 2, setOf(DayOfWeek.MONDAY, DayOfWeek.SUNDAY))),
            steps = listOf(TaskItem.Step(title = "Fill the can", isDone = true), TaskItem.Step(title = "Front bed")),
        )
        val later = TaskItem("later", "Mow", schedule = Schedule.of(day, repeats = TaskRepeat(TaskRepeat.Unit.MONTH, 3, afterCompletion = true)), created = now)
        val habit = Habit(name = "Walk", tint = Tint.PINK, start = day)
        var id = ""
        opened { storage ->
            val library = storage.library
            library.add(home)
            library.add(beds)
            id = library.addNote("Camping", beds.id, now).id
            library.updateNote(id) { it.withContent(content).copy(isPinned = true, status = NoteStatus.ON_HOLD) }
            library.add(project)
            library.add(timed)
            library.add(TaskItem("dated", "Buy seeds", schedule = Schedule.of(day), created = now))
            library.complete("dated", day, now)
            library.add(later)
            library.arrange(listOf("later", "timed"), day)
            library.add(habit)
            library.setCheckIn(habit.id, day, day) { CheckIn(true, "By the river") }
        }
        opened { storage ->
            val note = storage.state.note(id)!!
            assertEquals(listOf("Camping", listOf(beds.id), true, NoteStatus.ON_HOLD), listOf(note.title, note.notebookIds, note.isPinned, note.status))
            assertNull(note.content)
            assertEquals("Pack the tent #trip list", note.text)
            assertEquals(listOf("trip"), note.tags)
            storage.load(id)
            assertEquals(content, storage.state.note(id)!!.content)
            assertEquals(listOf(home, beds), storage.state.notebooks)
            assertEquals(listOf(project), storage.state.projects)
            // The storage sets the time it was made itself.
            val found = storage.state.task("timed")!!
            assertEquals(timed.copy(created = found.created, sort = found.sort, dayOrder = 1), found)
            assertEquals(later.schedule, storage.state.task("later")!!.schedule)
            assertTrue(storage.state.task("dated")!!.isDone)
            assertEquals(day, storage.state.task("dated")!!.due)
            assertEquals(CheckIn(true, "By the river"), storage.state.checkIn(habit.id, day))
            assertEquals(1, storage.state.noteDays!!.values.sum())
            // Taken back and deleted again.
            val restore = storage.library.deleteProject(project.id, withTasks = true)!!
            assertTrue(storage.save())
            restore()
            storage.library.deleteTask("dated")
            storage.library.deleteHabit(habit.id)
        }
        opened { storage ->
            assertEquals(project, storage.state.project(project.id))
            assertEquals(project.id, storage.state.task("timed")?.projectId)
            assertNull(storage.state.task("dated"))
            assertNull(storage.state.habit(habit.id))
        }
    }

    @Test fun savesWhatIsStillBeingTyped() {
        val typed = document("Half a sentence")
        var id = ""
        opened { storage ->
            id = storage.library.addNote(notebookId = null, now = now).id
            assertTrue(storage.save())
            assertTrue("A note without anything in it is not kept", storage.library.storedNotes.isEmpty())
            storage.draft = { if (it == id) Storage.Draft("Draft", typed) else null }
            storage.typed(id)
            assertTrue(storage.save())
            assertEquals("Lists wait until typing pauses", "", storage.state.note(id)!!.title)
        }
        opened { storage ->
            storage.load(id)
            assertEquals("Draft", storage.state.note(id)!!.title)
            assertEquals(typed, storage.state.note(id)!!.content)
        }
    }

    /** The current app stores more than this one shows. Editing here must not lose it. */
    @Test fun leavesAloneWhatItDoesNotShow() {
        val noon = 1_798_023_600_000
        fun task(id: String, vararg fields: Pair<String, Any?>) = jsonOf(
            "id" to id, "title" to id, "description" to "", "status" to "todo", "priority" to 0, "sort" to 7.5,
        ).with(*fields).outgoing(0)
        val project = jsonOf("id" to "p", "name" to "Work", "description" to "", "status" to "active", "color" to "#123456", "sort" to 3.0)
        val trip = jsonOf("kind" to "allDay", "start" to "2026-12-20", "end" to "2026-12-24")
        val tokyo = jsonOf("kind" to "range", "start" to noon, "end" to noon + 3_600_000, "timeZone" to "Asia/Tokyo")
        fun records() = file { it.call("projects") }
        file {
            it.call("save_projects", jsonOf("projects" to listOf(project.outgoing(0)), "tasks" to listOf(
                task("trip", "schedule" to trip, "dueLinked" to true, "reminders" to listOf(0, 30)),
                task("planned", "schedule" to tokyo, "dueDate" to "2026-12-30", "startDate" to "2026-12-01"),
                task("dropped", "status" to "cancelled"),
            )))
        }
        val before = records()["tasks"].list.associateBy { it.id }
        opened { storage ->
            assertEquals(setOf("trip", "planned"), storage.state.tasks.map { it.id }.toSet())
            assertEquals(Schedule.of(day), storage.state.task("trip")!!.schedule)
            assertEquals(Schedule.of(LocalDate.of(2026, 12, 30)), storage.state.task("planned")!!.schedule)
            for (id in listOf("trip", "planned")) storage.library.updateTask(id) { it.copy(title = "$id!") }
            storage.library.updateProject("p") { it.copy(name = "Job") }
        }
        for (new in records()["tasks"].list) {
            val old = before[new.id] as JsonObject
            assertEquals(if (new.id == "dropped") old else old.with("title" to "${new.id}!", "revision" to new.revision, "updated" to new["updated"]), new)
        }
        assertEquals("#123456", records()["projects"].list.single()["color"].string)
        // Moving to another day moves all days of the trip, and only the deadline of the planned one.
        opened { storage ->
            for (id in listOf("trip", "planned")) storage.library.updateTask(id) { it.copy(schedule = Schedule.of(LocalDate.of(2026, 12, 26))) }
            storage.library.updateProject("p") { it.copy(tint = Tint.CORAL) }
        }
        val after = records()["tasks"].list.associateBy { it.id }
        assertEquals(trip.with("start" to "2026-12-23", "end" to "2026-12-27"), after["trip"]["schedule"])
        assertEquals(tokyo, after["planned"]["schedule"])
        assertEquals("2026-12-26", after["planned"]["dueDate"].string)
        assertEquals(Tint.CORAL.hex, records()["projects"].list.single()["color"].string)
        opened { it.library.updateTask("planned") { task -> task.copy(schedule = Schedule.of(day, LocalTime.of(15, 30))) } }
        val planned = records()["tasks"].list.first { it.id == "planned" }
        assertEquals(day.atTime(15, 30).atZone(zone).toInstant().toEpochMilli(), planned["schedule"]["start"].long)
        assertNull(planned["dueDate"])
    }

    @Test fun keepsSavingAroundARefusedRecord() {
        opened { storage ->
            storage.library.add(TaskItem("good", "Fine", created = now))
            storage.library.add(TaskItem("bad", "x".repeat(501), created = now))
            storage.library.addNote("Also fine", null, now)
            assertFalse(storage.save())
            assertNotNull(storage.problems.value.message)
            assertEquals(1, storage.library.storedNotes.size)
            storage.library.updateTask("bad") { it.copy(title = "Shorter") }
            assertTrue(storage.save())
            assertTrue(storage.problems.value.isEmpty)
        }
        opened { assertEquals(setOf("Fine", "Shorter"), it.state.tasks.map { task -> task.title }.toSet()) }
    }

    @Test fun triesAgainAfterTheFileWasBusy() {
        opened { storage ->
            val id = storage.library.addNote("First", null, now).id
            assertTrue(storage.save())
            // Another program holds the file for longer than the library waits.
            val other = ProcessBuilder("/usr/bin/sqlite3", File(folder, "library.sqlite3").path).redirectErrorStream(true).start()
            other.outputStream.write("BEGIN IMMEDIATE;\nSELECT 'locked';\n".toByteArray())
            other.outputStream.flush()
            assertEquals("locked", other.inputStream.bufferedReader().readLine())
            storage.library.updateNote(id) { it.copy(title = "Second") }
            assertFalse(storage.save())
            assertNotNull(storage.problems.value.message)
            storage.library.updateNote(id) { it.copy(title = "Third") }
            other.outputStream.close()
            other.waitFor()
            assertTrue(storage.retry())
            assertTrue(storage.problems.value.isEmpty)
        }
        opened { assertEquals(listOf("Third"), it.state.notes.map { note -> note.title }) }
    }

    // Conflicts

    /** Writes in a note here after another device did. */
    private fun conflicted(check: suspend (Storage, String) -> Unit) {
        var id = ""
        opened { id = it.library.addNote("Soup", null, now).id }
        // Its revision goes up without this app knowing, as when the file is changed behind its back.
        opened(saves = false) { storage ->
            storage.load(id)
            changeBehind(id)
            storage.library.updateNote(id) { it.withContent(document("Mine")) }
            assertFalse(storage.save())
            assertEquals(setOf(id), storage.problems.value.conflicts)
            assertEquals("Mine", storage.state.note(id)!!.text)
        }
        opened(saves = false) { check(it, id) }
        opened { assertTrue("Nothing is left to resolve", it.problems.value.isEmpty) }
    }
    private fun changeBehind(id: String) {
        val content = document("Theirs").json.toString()
        val sql = "UPDATE notes SET revision=revision+1, title='Theirs', body='$content', plain_text='Theirs' WHERE id='$id';"
        val process = ProcessBuilder("/usr/bin/sqlite3", "-bail", File(folder, "library.sqlite3").path, sql).redirectErrorStream(true).start()
        assertEquals("", process.inputStream.bufferedReader().readText())
        assertEquals(0, process.waitFor())
    }
    private fun texts() = file { file -> file.call("library")["notes"].list.map { it["title"].string to it["text"].string }.toSet() }

    @Test fun keepsMyVersion() {
        conflicted { storage, id ->
            assertEquals("Found again after a restart", setOf(id), storage.problems.value.conflicts)
            assertEquals("Mine", storage.state.note(id)!!.text)
            storage.resolve(id, Storage.Resolution.MINE)
            assertTrue(storage.problems.value.isEmpty)
        }
        assertEquals(setOf("Soup" to "Mine"), texts())
    }
    @Test fun keepsTheirVersion() {
        conflicted { storage, id ->
            storage.resolve(id, Storage.Resolution.THEIRS)
            assertEquals("Theirs", storage.state.note(id)!!.text)
            storage.library.updateNote(id) { it.copy(title = "Edited after") }
            assertTrue(storage.save())
        }
        assertEquals(setOf("Edited after" to "Theirs"), texts())
    }
    @Test fun keepsBothVersions() {
        conflicted { storage, id -> storage.resolve(id, Storage.Resolution.BOTH) }
        assertEquals(setOf("Theirs" to "Theirs", "Soup (conflict copy)" to "Mine"), texts())
    }

    @Test fun opensALibraryOnlyOnce() = opened {
        val second = runCatching { Storage.open(folder, NoTokens, CoroutineScope(SupervisorJob())) }.exceptionOrNull()
        assertTrue("$second", second is StorageError)
    }

    /** What the storage promises about saves whose reply never came. */
    @Test fun doesNotSaveTwice() = file { file ->
        val input = jsonOf(
            "id" to "n", "title" to "A", "notebookIds" to emptyList<String>(), "quickAccess" to false, "tags" to emptyList<String>(), "text" to "",
            "content" to document("A").json, "pinned" to false, "trashed" to false, "expectedRevision" to 0, "operationId" to "one",
        )
        assertEquals(file.call("save_note", input), file.call("save_note", input))
    }
    @Test fun carriesAnyText() {
        val text = "é 🙂 \u0000 \uD83D 漢字"
        opened { it.library.addNote(text, null, now) }
        // Half a character can't be stored, and becomes a question mark like in any other text file.
        opened { assertEquals("é 🙂 \u0000 ? 漢字", it.state.notes.single().title) }
    }

    /** Another process saves until it is killed in the middle of it. What it said was saved has to be there. */
    @Test fun survivesBeingKilled() {
        var acknowledged = 0
        val output = File.createTempFile("saved", null).also { it.deleteOnExit() }
        repeat(12) { round ->
            val java = File(System.getProperty("java.home"), "bin/java").path
            val process = ProcessBuilder(
                java, "-Djava.library.path=${System.getProperty("java.library.path")}", "-cp", System.getProperty("java.class.path"),
                "local.stash.storage.SaveUntilKilled", folder.path,
            ).redirectError(ProcessBuilder.Redirect.INHERIT).redirectOutput(output).start()
            while (output.length() < 10 && process.isAlive) Thread.sleep(1)
            Thread.sleep(20 + round * 17L)
            process.destroyForcibly().waitFor()
            // The last line may be cut off.
            val last = output.readText().substringBeforeLast('\n').substringAfterLast('\n').toInt()
            opened { storage ->
                val note = storage.state.notes.single()
                storage.load(note.id)
                assertTrue("Saved $last but found ${note.title}", note.title.toInt() >= last)
                assertEquals(document(note.title.repeat(400)), storage.state.note(note.id)!!.content)
            }
            assertTrue(last > acknowledged)
            acknowledged = last
        }
    }

    @Test fun reachesTheTokensOfTheApp() {
        val saved = HashMap<String, String>()
        val tokens = object : TokenStore {
            override fun save(device: String, token: String) = if (token == "locked") error("Phone is locked") else saved[device] = token
            override fun load(device: String) = if (saved[device] == "damaged") error("Damaged") else saved.getValue(device)
        }
        assertEquals("abc", TokenCheck.saveAndLoad(tokens, "abc"))
        assertEquals(mapOf("device" to "abc"), saved)
        assertEquals("Could not securely save the device token. Try connecting again.", TokenCheck.saveAndLoad(tokens, "locked"))
        assertEquals("Could not read the saved device token. Open Sync settings to reconnect.", TokenCheck.saveAndLoad(tokens, "damaged"))
    }

    /** Opening a note must not change it, not even to fill in what the format got later. */
    @Test fun savesNothingUnedited() {
        val id = "old"
        val old = Node.read(jsonOf("type" to "doc", "content" to listOf(jsonOf("type" to "heading", "attrs" to jsonOf("level" to 2))))).json
        val bare = jsonOf("type" to "doc", "content" to listOf(jsonOf("type" to "heading", "attrs" to jsonOf("level" to 2))))
        assertFalse(old == bare)
        file {
            it.call("save_note", jsonOf(
                "id" to id, "title" to "Old", "notebookIds" to emptyList<String>(), "quickAccess" to false, "tags" to emptyList<String>(),
                "text" to "", "content" to bare, "pinned" to false, "trashed" to false, "expectedRevision" to 0, "operationId" to "one",
            ))
        }
        opened { storage ->
            storage.load(id)
            storage.typed(id)
        }
        val note = file { it.call("note", jsonOf("id" to id)) }
        assertEquals(1L, note.revision)
        assertEquals(bare, note["content"])
        // Changing a detail leaves the content alone as well.
        opened { storage ->
            storage.load(id)
            storage.library.updateNote(id) { it.copy(isPinned = true) }
        }
        assertEquals(bare, file { it.call("note", jsonOf("id" to id)) }["content"])
    }

    @Test fun keepsARealLibrary() {
        val copy = System.getenv("STASH_LIBRARY_COPY").orEmpty()
        assumeTrue("Only with a copy, see android/test-library-copy.sh", copy.isNotEmpty())
        checkCopy(File(copy))
    }
}

/** The way from Rust to the app's tokens, in debug builds of `crates/stash-jni` only. */
internal object TokenCheck {
    init { System.loadLibrary("stash_jni") }
    external fun saveAndLoad(tokens: TokenStore, token: String): String
}

/** Counts up in one note, and says each number once it is saved. */
object SaveUntilKilled {
    @JvmStatic fun main(arguments: Array<String>) = runBlocking {
        val storage = Storage.open(File(arguments[0]), NoTokens, CoroutineScope(coroutineContext + SupervisorJob()))
        val library: Library = storage.library
        val id = library.state.notes.firstOrNull()?.id ?: library.addNote("0", null, Instant.now()).id
        var count = library.state.note(id)!!.title.toInt()
        while (true) {
            count++
            library.updateNote(id) { it.copy(title = "$count").withContent(document("$count".repeat(400))) }
            check(storage.save())
            println(count)
        }
    }
}
