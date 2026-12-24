package local.stash.storage

import java.time.DateTimeException
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import local.stash.model.CheckIn
import local.stash.model.Habit
import local.stash.model.HabitFrequency
import local.stash.model.Note
import local.stash.model.NoteStatus
import local.stash.model.Notebook
import local.stash.model.Priority
import local.stash.model.Project
import local.stash.model.ProjectStatus
import local.stash.model.RemindedTask
import local.stash.model.ReminderMoment
import local.stash.model.Schedule
import local.stash.model.TaskItem
import local.stash.model.TaskRepeat
import local.stash.model.TaskStage
import local.stash.model.Tint

// Between stored records and what the app shows. Saving starts from the stored record and only changes
// what was changed here, so everything this app doesn't show yet stays as it is.

private fun day(text: String?): LocalDate? = try { text?.let(LocalDate::parse) } catch (_: DateTimeException) { null }
private fun time(text: String?): LocalTime? = try { text?.let(LocalTime::parse) } catch (_: DateTimeException) { null }
/** The stored color, unless another tint was chosen. */
private fun JsonObject?.color(tint: Tint): String = this["color"].string?.takeIf { Tint.of(it) == tint } ?: tint.hex
private val JsonElement.tint: Tint get() = Tint.of(text("color"))

internal fun notebook(record: JsonElement) = Notebook(
    record.id, record.text("name"), record.tint, record["parentId"].string, isLinked = record["rootId"].string != null,
)
internal fun Notebook.record(stored: JsonObject?): JsonObject =
    (stored ?: jsonOf("icon" to "notebook")).with("id" to id, "name" to name, "color" to stored.color(tint), "parentId" to parentId)

internal fun note(record: JsonElement, progress: Note.Progress?) = Note(
    record.id, record.text("title"), record["notebookIds"].strings, record["tags"].strings,
    status = record["status"].string?.let { id -> NoteStatus.entries.firstOrNull { it.id == id } },
    isPinned = record["pinned"].bool, isQuickAccess = record["quickAccess"].bool, isTrashed = record["trashed"].bool,
    isLinked = record["source"] != null, updated = Instant.ofEpochMilli(record["updated"].long ?: 0),
    text = record["text"].string.orEmpty().oneLine(), progress = progress,
)
/** Turns every run of spaces and line breaks into one space. By hand, since a library has megabytes of text. */
private fun String.oneLine(): String {
    val line = StringBuilder(length)
    for (character in this) if (character > ' ') line.append(character) else if (line.isNotEmpty() && line.last() != ' ') line.append(' ')
    return line.trimEnd().toString()
}
/** Everything that is saved besides the content. */
internal fun Note.hasSameDetails(other: Note): Boolean =
    title == other.title && notebookIds == other.notebookIds && status == other.status && isPinned == other.isPinned &&
        isQuickAccess == other.isQuickAccess && isTrashed == other.isTrashed

internal fun project(record: JsonElement) = Project(
    record.id, record.text("name"), record.tint, record.text("description"),
    ProjectStatus.entries.firstOrNull { it.id == record["status"].string } ?: ProjectStatus.ACTIVE,
    day(record["startDate"].string), day(record["endDate"].string), record["notebookId"].string,
)
internal fun Project.record(stored: JsonObject?, sort: Double): JsonObject = (stored ?: jsonOf("sort" to sort)).with(
    "id" to id, "name" to name, "description" to details, "status" to status.id, "startDate" to start?.toString(),
    "endDate" to end?.toString(), "notebookId" to notebookId, "color" to stored.color(tint), "deletedAt" to null,
)

private fun JsonElement?.reminders() = this["reminders"]?.list?.mapNotNull { it.long?.toInt() }
/** A timed work schedule wins even if the editor is showing a separate deadline. */
internal fun remindedTask(record: JsonElement, zone: ZoneId): RemindedTask? {
    if (record.isDeleted || record["status"].string in listOf("done", "cancelled")) return null
    val plan = record["schedule"]
    val moment = if (plan != null && plan["kind"].string != "allDay") {
        ReminderMoment(Instant.ofEpochMilli(plan["start"].long ?: return null), ReminderMoment.Kind.START)
    } else {
        val linked = record["dueLinked"].bool && plan != null
        val due = if (linked) day(plan["end"].string)?.minusDays(1) else day(record["dueDate"].string)
        val date = due ?: day(plan["start"].string) ?: return null
        val clock = if (linked) null else record["dueTime"].string?.let { time(it) ?: return null }
        ReminderMoment.due(date, clock, zone)
    }
    return RemindedTask(record.id, record.text("title"), true, moment, record.reminders())
}

private fun steps(record: JsonElement?) = record["checklist"].list.map { TaskItem.Step(it.id, it.text("title"), it["done"].bool) }
/** Leave unknown statuses from newer clients untouched. */
internal fun task(record: JsonElement, zone: ZoneId): TaskItem? {
    val stage = TaskStage.entries.firstOrNull { it.key == record["status"].string } ?: return null
    val created = Instant.ofEpochMilli(record["created"].long ?: 0)
    return TaskItem(
        record.id, record.text("title"), record.text("description"), record["projectId"].string,
        Priority.entries.getOrNull(record["priority"].long?.toInt() ?: 0) ?: Priority.NONE, shown(record, zone).schedule,
        record["tags"].strings, steps(record), isStarted = stage == TaskStage.DOING, isCancelled = stage == TaskStage.CANCELLED,
        completed = if (stage == TaskStage.DONE) record["completedAt"].long?.let(Instant::ofEpochMilli) ?: created else null,
        created = created, sort = record["sort"].double,
        reminders = record.reminders(), notebookId = record["notebookId"].string,
    )
}
internal fun TaskItem.record(stored: JsonObject?, zone: ZoneId): JsonObject {
    var record = (stored ?: jsonOf("dueLinked" to false, "sort" to 0.0, "created" to created.toEpochMilli())).with(
        "id" to id, "title" to title, "description" to details, "projectId" to projectId,
        "notebookId" to notebookId, "priority" to priority.ordinal,
        "status" to stage.key, "deletedAt" to null,
    )
    if (sort != null && sort != record["sort"].double) record = record.with("sort" to sort)
    if (reminders != stored.reminders()) record = record.with("reminders" to reminders)
    if (tags != stored["tags"].strings) record = record.with("tags" to tags)
    if (steps != steps(stored)) {
        record = record.with("checklist" to steps.map { jsonOf("id" to it.id, "title" to it.title, "done" to it.isDone) })
    }
    // A date without room for its rule keeps the rule until one of them is changed.
    val old = shown(record, zone)
    return if (old.schedule == schedule) record else record.scheduled(schedule, old, zone)
}

/** How the app shows the dates. [fits] is false when the stored schedule has more to it, such as several days. */
internal class Shown(val schedule: Schedule, val fits: Boolean)
internal fun shown(record: JsonElement, zone: ZoneId): Shown {
    val repeats = record["repeat"]?.let { rule ->
        TaskRepeat(
            TaskRepeat.Unit.valueOf(rule.text("unit").uppercase()), rule["interval"].long?.toInt() ?: 1,
            rule["weekdays"].list.mapNotNull { day -> day.long?.toInt()?.let(DayOfWeek::of) }.toSet(),
            rule["monthDay"].long?.toInt(), rule["from"].string == "completion",
        )
    }
    val plan = record["schedule"]
    // A deadline of its own comes first. The time set aside to work on it is not shown yet.
    if (record["dueDate"] != null || plan == null || !record.hasLinkedSchedule) {
        return Shown(Schedule.of(day(record["dueDate"].string), time(record["dueTime"].string), repeats = repeats), fits = plan == null)
    }
    if (plan["kind"].string == "allDay") {
        val last = day(plan["end"].string)?.minusDays(1)
        return Shown(Schedule.of(last, repeats = repeats), fits = day(plan["start"].string) == last)
    }
    fun moment(milliseconds: Long) = Instant.ofEpochMilli(milliseconds).atZone(zone).toLocalDateTime().truncatedTo(ChronoUnit.MINUTES)
    val start = plan["start"].long ?: throw StorageError("Storage error: A task has a damaged schedule.")
    val end = plan["end"].long
    val first = moment(start)
    return when {
        end == null -> Shown(Schedule.of(first.toLocalDate(), first.toLocalTime(), repeats = repeats), fits = true)
        end - start < 86_400_000 ->
            Shown(Schedule.of(first.toLocalDate(), first.toLocalTime(), moment(end).toLocalTime(), repeats), fits = true)
        else -> Shown(Schedule.of(moment(end - 1).toLocalDate(), repeats = repeats), fits = false)
    }
}
private val JsonElement.hasLinkedSchedule: Boolean get() = this["schedule"] != null && (this["dueLinked"].bool || this["dueDate"] == null)

/** Stores new dates the way the current app does: a time makes a schedule, a day alone is a due date. */
private fun JsonObject.scheduled(new: Schedule, old: Shown, zone: ZoneId): JsonObject {
    val before = old.schedule
    val rule = new.repeats
    val record = if (rule == before.repeats) this else with(
        "repeat" to rule?.let {
            jsonOf("unit" to it.unit.name.lowercase(), "interval" to it.interval, "from" to if (it.afterCompletion) "completion" else "schedule")
                .with("weekdays" to it.weekdays.sorted().map(DayOfWeek::getValue).ifEmpty { null }, "monthDay" to it.monthDay)
        },
    )
    val day = new.day
    val time = new.time
    if (before.day == day && before.time == time && before.endTime == new.endTime) return record
    if (!old.fits && before.day != null && day != null && before.time == time && before.endTime == new.endTime) {
        // Only the day was changed. What isn't shown moves along or stays.
        if (!hasLinkedSchedule) return record.with("dueDate" to day.toString())
        return record.with("schedule" to (this["schedule"] as JsonObject).moved(ChronoUnit.DAYS.between(before.day, day), zone))
    }
    val dated = record.with("schedule" to null, "dueLinked" to false, "dueDate" to day?.toString(), "dueTime" to time?.toString())
    // A time that the clocks skip on that day has no moment.
    val start = if (day != null && time != null) moment(day, time, zone) ?: return dated else return dated
    val plan = new.endTime?.let { endTime ->
        val end = moment(if (endTime <= time) day.plusDays(1) else day, endTime, zone) ?: return dated
        jsonOf("kind" to "range", "start" to start, "end" to end, "timeZone" to zone.id)
    } ?: jsonOf("kind" to "point", "start" to start, "timeZone" to zone.id)
    return dated.with("schedule" to plan, "dueLinked" to true, "dueDate" to null, "dueTime" to null)
}
private fun moment(day: LocalDate, time: LocalTime, zone: ZoneId): Long? =
    day.atTime(time).atZone(zone).takeIf { it.toLocalTime() == time }?.toInstant()?.toEpochMilli()
private fun JsonObject.moved(days: Long, zone: ZoneId): JsonObject {
    fun moved(key: String): Any? {
        this[key].string?.let { return day(it)?.plusDays(days)?.toString() ?: it }
        val own = try { ZoneId.of(this["timeZone"].string.orEmpty()) } catch (_: DateTimeException) { zone }
        return this[key].long?.let { Instant.ofEpochMilli(it).atZone(own).plusDays(days).toInstant().toEpochMilli() }
    }
    return with("start" to moved("start"), "end" to moved("end"))
}

/** Null for a habit without a start. */
internal fun habit(record: JsonElement): Habit? {
    val frequency = record["frequency"]
    return Habit(
        record.id, record.text("name"), record.tint,
        when (frequency["kind"].string) {
            "weekdays" -> HabitFrequency.Weekdays(frequency["days"].list.mapNotNull { day -> day.long?.toInt()?.let(DayOfWeek::of) }.toSet())
            "weekly" -> HabitFrequency.Weekly(frequency["times"].long?.toInt() ?: 1)
            else -> HabitFrequency.Daily
        },
        day(record["startDate"].string) ?: return null, isArchived = record["archivedAt"] != null,
    )
}
internal fun Habit.record(stored: JsonObject?, sort: Double, now: Instant): JsonObject {
    val new = when (val frequency = frequency) {
        HabitFrequency.Daily -> jsonOf("kind" to "daily")
        is HabitFrequency.Weekdays -> jsonOf("kind" to "weekdays", "days" to frequency.days.sorted().map(DayOfWeek::getValue))
        is HabitFrequency.Weekly -> jsonOf("kind" to "weekly", "times" to frequency.times)
    }
    val old = stored?.let(::habit)
    return (stored ?: jsonOf("sort" to sort)).with(
        "id" to id, "name" to name, "color" to stored.color(tint), "startDate" to start.toString(),
        "frequency" to if (old?.frequency == frequency) stored["frequency"] else new,
        "archivedAt" to if (isArchived) stored["archivedAt"].long ?: now.toEpochMilli() else null, "deletedAt" to null,
    )
}
internal fun checkIn(record: JsonElement) = CheckIn(record["done"].bool, record["note"].string.orEmpty())

/** A record on its way in. The storage sets the times itself. */
internal fun JsonObject.outgoing(revision: Long, deleted: Boolean = false): JsonObject = with("expectedRevision" to revision, "deleted" to deleted)
