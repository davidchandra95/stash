package local.stash.model

import java.io.File
import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import local.stash.document.Node
import org.junit.Assert.assertEquals

/**
 * Cases in `fixtures/tasks`, recorded from the current app. `STASH_TASK_FIXTURES` replays a larger recording
 * from another folder.
 */
internal fun cases(name: String): JsonArray {
    val folder = System.getenv("STASH_TASK_FIXTURES")?.let(::File) ?: File(System.getProperty("stash.fixtures"), "tasks")
    return Json.parseToJsonElement(File(folder, name).readText()).jsonArray.also { check(it.isNotEmpty()) { "$name is empty" } }
}

internal operator fun JsonElement.get(key: String): JsonElement? = jsonObject[key]?.takeIf { it != JsonNull }
internal fun JsonElement.list(key: String): List<JsonElement> = this[key]?.jsonArray.orEmpty()
internal val JsonElement.string get() = jsonPrimitive.content
internal val JsonElement.int get() = jsonPrimitive.int
internal val JsonElement.long get() = jsonPrimitive.long
/** "t1 2026-11-03 540", with "-" for nothing. */
internal val JsonElement.line get() = jsonArray.joinToString(" ") { it.jsonPrimitive.contentOrNull ?: "-" }

/** Collects differences, so that one run shows all kinds of them. */
internal class Differences {
    private val found = LinkedHashMap<String, MutableList<String>>()
    fun compare(what: String, expected: Any?, actual: Any?, case: Any) {
        if (expected != actual) found.getOrPut(what) { ArrayList() } += "$what in $case\n  expected $expected\n  actual   $actual"
    }
    fun check() = assertEquals("", found.values.joinToString("\n\n") { "${it.size}x ${it.minBy(String::length)}" })
}

internal fun day(text: String): LocalDate = LocalDate.parse(text)
internal fun time(text: String): LocalTime = LocalTime.parse(text)
internal val today = day("2026-12-23")
internal val now: Instant = today.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant()
internal fun task(id: String, due: LocalDate? = null, time: String? = null) =
    TaskItem(id, id, created = now, schedule = Schedule.of(due, time?.let(::time)))

/** The Mac app's made-up library, dated around [today]. */
internal fun sample(): LibraryState {
    val json = Json.parseToJsonElement(File(System.getProperty("stash.sample")).readText())
    fun tint(item: JsonElement) = Tint.valueOf(item["tint"]!!.string.uppercase())
    fun JsonElement.isTrue(key: String) = this[key]?.jsonPrimitive?.boolean == true
    fun JsonElement.strings(key: String) = list(key).map { it.string }
    fun JsonElement.dayIn(key: String) = this[key]?.let { today.plusDays(it.long) }
    val habits = json.list("habits").map { item ->
        val frequency = item["weekdays"]?.let { days -> HabitFrequency.Weekdays(days.jsonArray.map { DayOfWeek.of(it.int) }.toSet()) }
            ?: item["timesAWeek"]?.let { HabitFrequency.Weekly(it.int) } ?: HabitFrequency.Daily
        Habit(
            item["id"]!!.string, item["name"]!!.string, tint(item), frequency,
            today.minusDays(item["startedDaysAgo"]!!.long), item.isTrue("archived"),
        )
    }
    return LibraryState(
        notebooks = json.list("notebooks").map { Notebook(it["id"]!!.string, it["name"]!!.string, tint(it), it["parentID"]?.string) },
        notes = json.list("notes").map { item ->
            Note(
                item["id"]!!.string, item["title"]!!.string, listOf(item["notebook"]!!.string), item.strings("tags"),
                item["status"]?.let { id -> NoteStatus.entries.first { it.id == id.string } },
                item.isTrue("pinned"), item.isTrue("quickAccess"), item.isTrue("trashed"),
                updated = now - Duration.ofSeconds((item["hoursAgo"]!!.jsonPrimitive.double * 3600).toLong()),
            ).withContent(Node.read(item["content"]!!))
        },
        projects = json.list("projects").map { item ->
            Project(
                item["id"]!!.string, item["name"]!!.string, tint(item), item["details"]!!.string,
                ProjectStatus.entries.first { it.id == item["status"]!!.string },
                item.dayIn("startsIn"), item.dayIn("endsIn"), item["notebook"]?.string,
            )
        },
        tasks = json.list("tasks").mapIndexed { index, item ->
            val due = item.dayIn("inDays")
            TaskItem(
                "task-${index + 1}", item["title"]!!.string, projectId = item["project"]?.string,
                priority = Priority.entries[item["priority"]?.int ?: 0],
                schedule = Schedule.of(due, item["time"]?.let { time(it.string) }, item["endTime"]?.let { time(it.string) }),
                tags = item.strings("tags"),
                steps = item.list("steps").map { TaskItem.Step(title = it.jsonArray[0].string, isDone = it.jsonArray[1].jsonPrimitive.boolean) },
                isStarted = item.isTrue("started"),
                completed = if (item.isTrue("done")) due!!.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant() else null,
                created = now - Duration.ofSeconds(86_400L + index),
            )
        },
        habits = habits,
        checkIns = habits.zip(json.list("habits")).associate { (habit, item) ->
            // A 1 for each day it was done, going back from today and then over again.
            val pattern = item["days"]!!.string
            habit.id to (0..item["startedDaysAgo"]!!.int).filter { pattern[it % pattern.length] == '1' && habit.isDue(today.minusDays(it.toLong())) }
                .associate { today.minusDays(it.toLong()) to CheckIn(true, item["notes"]?.get("$it")?.string.orEmpty()) }
        },
    )
}

/** A stored task of the current app, or null for one the native app leaves out. */
internal fun readTask(item: JsonElement): TaskItem? {
    val status = item["status"]!!.string
    if (status == "cancelled" || item["deletedAt"] != null) return null
    fun moment(key: String) = item[key]?.let { Instant.ofEpochMilli(it.long) }
    return TaskItem(
        item["id"]!!.string, item["title"]!!.string, projectId = item["projectId"]?.string,
        priority = Priority.entries[item["priority"]!!.int], schedule = Schedule.of(item["dueDate"]?.let { day(it.string) }),
        tags = item.list("tags").map { it.string }, completed = moment("completedAt"), created = moment("created")!!,
        sort = item["sort"]!!.jsonPrimitive.double,
    )
}
internal val JsonElement.zone: ZoneId get() = if (string == "UTC") ZoneOffset.UTC else ZoneId.of(string)
