package local.stash.storage

import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import kotlin.time.Duration.Companion.milliseconds
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import local.stash.document.Node
import local.stash.document.plainText
import local.stash.model.CheckIn
import local.stash.model.Habit
import local.stash.model.Notebook
import local.stash.model.Priority
import local.stash.model.Project
import local.stash.model.Schedule
import local.stash.model.TaskFilter
import local.stash.model.ProjectStatus
import local.stash.model.TaskItem
import local.stash.model.Tint
import local.stash.model.newId
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** Libraries that sync through a real server. Only `android/test-sync.sh` starts one, with made-up notes. */
class SyncTest {
    @get:Rule val temporary = TemporaryFolder()
    private val server = System.getenv("STASH_SYNC_TEST_URL").orEmpty()
    private val place = File(System.getenv("STASH_SYNC_TEST_DIR").orEmpty())
    private val day = LocalDate.of(2026, 12, 23)

    @Before fun onlyWithAServer() = assumeTrue(server.isNotEmpty())

    private class Tokens : TokenStore {
        var token: String? = null
        override fun save(device: String, token: String) { this.token = token }
        override fun load(device: String) = token!!
    }
    private class Device(val storage: Storage, val tokens: Tokens) {
        val library get() = storage.library
        val state get() = storage.library.state
        suspend fun sync() {
            storage.syncNow()
            assertNull(storage.sync.value.problem)
            assertTrue(storage.problems.value.isEmpty)
        }
        suspend fun text(id: String): String {
            storage.load(id)
            return state.note(id)!!.content!!.plainText
        }
        fun write(id: String, text: String) = library.updateNote(id) { it.withContent(document(text)).copy(updated = Instant.now()) }
        fun add(title: String, text: String): String = library.addNote(title, null, Instant.now()).id.also { write(it, text) }
    }
    private fun test(check: suspend CoroutineScope.(device: suspend (Boolean) -> Device) -> Unit) = runBlocking {
        val devices = ArrayList<Device>()
        val scope = CoroutineScope(coroutineContext + SupervisorJob())
        try {
            check { isConnected ->
                val tokens = Tokens()
                Device(Storage.open(temporary.newFolder(), tokens, scope), tokens).also {
                    devices += it
                    if (isConnected) {
                        val key = if (devices.size == 1) "a.key" else "b.key"
                        it.storage.connect(server, place.resolve(key).readText())
                    }
                }
            }
        } finally {
            proxy("hold", false)
            proxy("down", false)
            devices.forEach { it.storage.close() }
            scope.cancel()
        }
    }
    /** While a file with this name is there, the proxy does what it says. */
    private fun proxy(name: String, isOn: Boolean) {
        val file = place.resolve(name)
        if (isOn) file.writeText("") else file.delete()
    }

    @Test fun duplicateAndPermanentDeletionReachAnotherDevice() = test { device ->
        val a = device(true)
        val b = device(true)
        val original = a.add("Original", "Keep me")
        a.sync()
        b.sync()
        val copy = b.storage.duplicate(original)
        b.sync()
        a.sync()
        assertEquals("Keep me", a.text(copy.id))
        a.library.updateNote(copy.id) { it.copy(isTrashed = true) }
        a.sync()
        b.sync()
        val trash = b.state.note(copy.id)!!
        assertTrue(trash.isTrashed)
        b.storage.deleteTrashed(trash)
        b.sync()
        a.sync()
        assertNull(a.state.note(copy.id))
        assertNull(b.state.note(copy.id))
        assertEquals("Keep me", a.text(original))
        assertEquals("Keep me", b.text(original))
    }

    @Test fun directNotebookSurvivesAnEditAndCanBeClearedOnAnotherDevice() = test { device ->
        val a = device(true)
        val b = device(true)
        val book = Notebook(name = "Travel", tint = Tint.TEAL)
        val task = TaskItem(title = "Pack", notebookId = book.id, created = Instant.now())
        a.library.add(book)
        a.library.add(task)
        a.sync()
        b.sync()
        assertEquals(book.id, b.state.task(task.id)!!.notebookId)
        b.library.updateTask(task.id) { it.copy(title = "Pack bag") }
        b.sync()
        a.sync()
        assertEquals(book.id, a.state.task(task.id)!!.notebookId)
        assertEquals("Pack bag", a.state.task(task.id)!!.title)
        a.library.updateTask(task.id) { it.copy(notebookId = null) }
        a.sync()
        b.sync()
        assertNull(b.state.task(task.id)!!.notebookId)
    }

    @Test fun boardChangesSyncButFiltersStayOnTheDevice() = test { device ->
        val a = device(true)
        val b = device(true)
        val project = Project(name = "Plants", tint = Tint.TEAL, start = day, end = day.plusWeeks(4))
        val task = TaskItem(title = "Basil", projectId = project.id, created = Instant.now())
        val filter = TaskFilter(name = "Local view", projects = listOf(project.id))
        a.library.add(project)
        a.library.add(task)
        a.storage.setFilters(listOf(filter))
        a.sync()
        b.sync()
        assertEquals(project, b.state.project(project.id))
        assertTrue(b.storage.filters.value.isEmpty())
        b.library.updateTask(task.id) { it.copy(isStarted = true) }
        b.library.updateProject(project.id) { it.copy(status = ProjectStatus.ON_HOLD) }
        b.sync()
        a.sync()
        assertTrue(a.state.task(task.id)!!.isStarted)
        assertEquals(ProjectStatus.ON_HOLD, a.state.project(project.id)!!.status)
        assertEquals(listOf(filter), a.storage.filters.value)
        a.library.deleteProject(project.id, withTasks = false)
        a.sync()
        b.sync()
        assertNull(b.state.project(project.id))
        assertNull(b.state.task(task.id)!!.projectId)
    }

    @Test fun bringsEverythingToAnotherDevice() = test { device ->
        val a = device(true)
        val b = device(true)
        val book = Notebook(name = "Garden", tint = Tint.TEAL)
        a.library.add(book)
        val note = a.library.addNote("Beds", book.id, Instant.now()).id
        a.write(note, "Front and back")
        val project = Project(name = "Planting", tint = Tint.VIOLET)
        a.library.add(project)
        val task = TaskItem(
            newId(), "Water", projectId = project.id, priority = Priority.HIGH, created = Instant.now(),
            schedule = Schedule.of(day, LocalTime.of(9, 0), LocalTime.of(9, 30)),
        )
        a.library.add(task)
        val habit = Habit(name = "Weed", tint = Tint.LIME, start = day)
        a.library.add(habit)
        a.library.setCheckIn(habit.id, day, day) { CheckIn(true, "By the fence") }
        assertNull("Signing in sends nothing", a.storage.sync.value.lastSync)
        a.sync()
        assertNotNull(a.storage.sync.value.lastSync)
        assertEquals(0, a.storage.sync.value.pending)

        b.sync()
        assertEquals(book, b.state.notebook(book.id))
        assertEquals("Beds" to listOf(book.id), b.state.note(note)!!.let { it.title to it.notebookIds })
        assertEquals("Front and back", b.text(note))
        assertEquals(task.schedule to project.id, b.state.task(task.id)!!.let { it.schedule to it.projectId })
        assertEquals(CheckIn(true, "By the fence"), b.state.checkIn(habit.id, day))

        // And back: a change, a deletion and moving to the Trash.
        b.write(note, "Only the front")
        b.library.deleteTask(task.id)
        b.library.updateHabit(habit.id) { it.copy(name = "Weeding") }
        b.library.setCheckIn(habit.id, day, day) { it.copy(isDone = false) }
        b.sync()
        var synced = 0
        a.storage.onSynced = { synced++ }
        a.sync()
        assertEquals(1, synced)
        assertEquals("Only the front", a.state.note(note)!!.content!!.plainText)
        assertNull(a.state.task(task.id))
        assertEquals("Weeding", a.state.habit(habit.id)!!.name)
        assertEquals(CheckIn(false, "By the fence"), a.state.checkIn(habit.id, day))
        // Nothing new keeps the very same content, and can be saved over.
        val content = a.state.note(note)!!.content
        a.sync()
        assertSame(content, a.state.note(note)!!.content)
        a.library.updateNote(note) { it.copy(isTrashed = true) }
        a.sync()
        b.sync()
        assertTrue(b.state.note(note)!!.isTrashed)
    }

    @Test fun keepsBothWhenTwoDevicesWrite() = test { device ->
        val a = device(true)
        val b = device(true)
        val title = "Both ${newId()}"
        val note = a.add(title, "Start")
        a.sync()
        b.sync()
        b.storage.load(note)
        a.write(note, "From A")
        b.write(note, "From B")
        a.sync()
        b.sync()
        assertFalse(b.storage.sync.value.warnings.isEmpty())
        assertEquals("From A", b.text(note))
        val copy = b.state.notes.single { it.title == "$title (conflict copy)" }.id
        assertEquals("From B", b.text(copy))
        a.sync()
        assertNotNull(a.state.note(copy))
    }

    /** Typing goes into the editor, which the library only hears about when it saves. */
    @Test fun typingDuringASyncStays() = test { device ->
        val a = device(true)
        val b = device(true)
        val title = "Busy ${newId()}"
        val note = a.add(title, "One")
        val other = a.add("Other", "One")
        a.sync()
        b.sync()
        b.storage.load(other)
        b.write(other, "From B")
        b.sync()

        var typed: Node = document("Two")
        a.storage.draft = { if (it == note) Storage.Draft(title, typed) else null }
        a.storage.typed(note)
        proxy("hold", true)
        val sync = launch { a.sync() }
        delay(150)
        assertTrue(a.storage.sync.value.isRunning)
        // Written and saved while the server keeps us waiting.
        typed = document("Three")
        a.storage.typed(note)
        val task = TaskItem(newId(), "Meanwhile", created = Instant.now())
        a.library.add(task)
        assertTrue(a.storage.save())
        proxy("hold", false)
        // And without pause until it is done, so some of it falls into the moment it is applied.
        var count = 3
        while (a.storage.sync.value.isRunning) {
            typed = document("Number ${++count}")
            a.storage.typed(note)
            delay(1)
        }
        sync.join()
        assertTrue(a.storage.save())
        assertEquals("From B", a.text(other))
        assertNotNull(a.state.task(task.id))
        a.sync()
        b.sync()
        assertEquals("Number $count", b.text(note))
        assertEquals("Meanwhile", b.state.task(task.id)!!.title)
        assertFalse(a.state.notes.any { it.title == "$title (conflict copy)" })
    }

    /** The same note changes on both sides at the very moment that a sync is applied. */
    @Test fun keepsWhatIsTypedOverASyncedChange() = test { device ->
        val a = device(true)
        val b = device(true)
        val title = "Open ${newId()}"
        val note = a.add(title, "Start")
        a.sync()
        b.sync()
        b.storage.load(note)
        b.write(note, "From B")
        b.sync()
        var typed: Node? = null
        a.storage.draft = { id -> typed?.takeIf { id == note }?.let { Storage.Draft(title, it) } }
        // The app shows the synced version from then on.
        a.storage.onSynced = { typed = null }
        val sync = launch { a.sync() }
        // Up to the first moment in which typing can't be sent any more.
        var count = 0
        while (a.storage.sync.value.lastSync == null || a.storage.sync.value.isRunning || !sync.isCompleted) {
            if (a.state.note(note)!!.content!!.plainText == "Start") {
                typed = document("Typed ${++count}")
                a.storage.typed(note)
            }
            delay(1)
        }
        assertTrue(a.storage.save())
        a.sync()
        // Wherever it fell, neither side's words are gone.
        val all = a.state.notes.filter { it.title.startsWith(title) }.map { a.text(it.id) }
        assertTrue("$count $all", "From B" in all)
        assertTrue("$count $all", "Typed $count" in all)
    }

    @Test fun recoversWhenTheServerCannotBeReached() = test { device ->
        val a = device(true)
        val b = device(true)
        val title = "Offline ${newId()}"
        val note = a.add(title, "Written on a train")
        proxy("down", true)
        a.storage.syncNow()
        assertTrue(a.storage.sync.value.toString(), a.storage.sync.value.problem!!.contains("reach"))
        assertFalse(a.storage.sync.value.isRunning)
        assertTrue(a.storage.sync.value.pending > 0)
        a.write(note, "Written on a slow train")
        assertTrue(a.storage.save())
        proxy("down", false)
        a.sync()
        // What changed after the failed sync had begun goes with the one after it.
        a.sync()
        b.sync()
        assertEquals("Written on a slow train", b.text(note))
        assertFalse(a.state.notes.any { it.title == "$title (conflict copy)" })
    }

    @Test fun validatesTheKeyBeforeReplacingAConnection() = test { device ->
        val a = device(false)
        val wrong = "0".repeat(64)
        suspend fun refusal(url: String, key: String): StorageError {
            try { a.storage.connect(url, key) } catch (error: StorageError) { return error }
            error("Unexpectedly accepted an invalid connection")
        }
        assertTrue(refusal("http://localhost", wrong).message.contains("HTTPS"))
        assertTrue(refusal(server, "short").message.contains("64-character API key"))
        assertTrue(refusal(server, "g".repeat(64)).message.contains("64-character API key"))
        assertEquals("signedOut", refusal(server, wrong).code)
        assertFalse(a.storage.sync.value.isConnected)
        assertNull(a.tokens.token)

        val key = place.resolve("a.key").readText()
        a.storage.connect("  $server/ ", " $key ")
        assertEquals(server, a.storage.sync.value.server)
        assertNull(a.storage.sync.value.lastSync)
        assertTrue(a.tokens.token == key.trim())
        assertEquals("signedOut", refusal(server, wrong).code)
        assertTrue(a.tokens.token == key.trim())
        a.sync()
    }

    @Test fun rejectedSavedKeyPausesAutomaticSyncUntilReconnected() = test { device ->
        val a = device(true)
        a.tokens.token = "0".repeat(64)
        a.storage.setAutomaticSync(5)
        a.storage.syncNow()
        a.storage.refreshSync()
        assertTrue(a.storage.sync.value.needsApiKey)
        assertTrue(a.storage.sync.value.problem.orEmpty().contains("API key"))
        assertEquals(5, a.storage.sync.value.minutes)
        // A working key alone must not trigger a retry while the session is paused.
        a.tokens.token = place.resolve("a.key").readText().trim()
        a.storage.startAutomaticSync(minute = 20.milliseconds, pause = 50.milliseconds)
        delay(500)
        assertNull(a.storage.sync.value.lastSync)
        assertTrue(a.storage.sync.value.needsApiKey)

        val replacement = place.resolve("form.key").readText()
        a.storage.connect(server, replacement)
        assertTrue(a.tokens.token == replacement.trim())
        assertFalse(a.storage.sync.value.needsApiKey)
        assertNull(a.storage.sync.value.problem)
        assertEquals(5, a.storage.sync.value.minutes)
        repeat(100) { if (a.storage.sync.value.lastSync == null) delay(50) }
        assertNotNull(a.storage.sync.value.lastSync)
        a.storage.setAutomaticSync(0)
    }

    @Test fun syncsByItselfOncePaused() = test { device ->
        val a = device(true)
        a.storage.setAutomaticSync(minutes = 5)
        assertTrue(a.storage.save())
        a.storage.startAutomaticSync(minute = 20.milliseconds, pause = 500.milliseconds)
        val note = a.add("Automatic", "Start")
        for (number in 1..10) {
            a.write(note, "Typing $number")
            delay(50)
            assertNull(a.storage.sync.value.lastSync)
        }
        fun last() = a.storage.sync.value.lastSync
        suspend fun until(isDone: () -> Boolean) = repeat(100) { if (!isDone()) delay(50) }
        until { last() != null }
        val first = last()
        assertNotNull(first)
        until { last() != first }
        assertTrue("It goes on", last() != first)
        a.storage.setAutomaticSync(minutes = 0)
        until { !a.storage.sync.value.isRunning }
        val stopped = last()
        delay(900)
        assertEquals(stopped, last())
    }
}
