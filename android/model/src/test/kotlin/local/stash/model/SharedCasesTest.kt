package local.stash.model

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalTime
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive
import local.stash.document.Span
import org.junit.Test

/** Compares every rule with what the current app did in the same made-up cases. */
class SharedCasesTest {
    @Test fun readsTaskText() {
        val differences = Differences()
        for (case in cases("input.json")) {
            val text = case["text"]!!.string
            val dates = SmartInput.dates(text, day(case["today"]!!.string))
            val times = SmartInput.times(text)
            val tags = SmartInput.tags(text)
            fun compare(what: String, actual: List<String>) = differences.compare(what, case.list(what).map { it.line }, actual, case)
            fun Span.line() = "$from $to"
            compare("dates", dates.map { "${it.span.line()} ${it.value}" })
            compare("times", times.map { "${it.span.line()} ${it.value.start} ${it.value.end ?: "-"}" })
            compare("tags", tags.map { "${it.span.line()} ${it.value}" })
            val title = case["title"]?.string ?: continue
            val words = listOfNotNull(dates.lastOrNull()?.span, times.lastOrNull()?.span) + tags.map { it.span }
            differences.compare("title", title, SmartInput.title(text, words), case)
        }
        differences.check()
    }

    @Test fun laysOutTheCalendar() {
        val differences = Differences()
        for (case in cases("calendar.json")) {
            val current = day(case["today"]!!.string)
            fun compare(what: String, expected: Any?, actual: Any?) = differences.compare(what, expected, actual, case["today"]!!)
            val tasks = case.list("tasks").map { item ->
                val row = item.jsonArray.map { cell -> cell.takeIf { it != JsonNull }?.string }
                TaskItem(
                    row[0]!!, "", schedule = Schedule.of(row[1]?.let(::day), row[2]?.let(::time), row[3]?.let(::time)),
                    isStarted = row[4] == "doing", completed = Instant.EPOCH.takeIf { row[4] == "done" }, projectId = row[5],
                    created = Instant.EPOCH,
                )
            }
            // 0 is Sunday.
            val firstDay = if (case["firstDay"]!!.int == 0) DayOfWeek.SUNDAY else DayOfWeek.MONDAY
            val days = CalendarView.WEEK.days(current, firstDay)
            compare(
                "blocks", case.list("timed").map { it.line }.sorted(),
                days.flatMap { CalendarLayout.blocks(tasks, it, case["minimum"]!!.int) }
                    .map { "${it.task.id} ${it.day} ${it.start} ${it.end} ${it.lane} ${it.lanes}" }.sorted(),
            )
            compare(
                "all day", case.list("allDay").map { it.line }.sorted(),
                tasks.filter { it.time == null && it.due in days }.map { "${it.id} ${it.due}" }.sorted(),
            )
            for (move in case.list("moves")) {
                fun number(key: String) = move[key]!!.int
                val task = tasks.first { it.id == move["id"]!!.string }
                val block = CalendarLayout.blocks(listOf(task), day(move["day"]!!.string)).single()
                val top = CalendarLayout.snappedTop(block, number("grab").toDouble(), number("pointer").toDouble())
                val start = CalendarLayout.start(block, day(move["target"]!!.string), top)
                compare("move", "${number("landed")} ${move["start"]!!.line}", "$top ${start.day} ${start.minute}")
                // A task here is at most a day long, the current app has no limit.
                val length = number("edge") + (if (block.isContinued) 1440 else 0) - task.time!!.minutes
                compare("resize", minOf(1440, number("length")), task.moved(CalendarDrop.Length(length)).schedule.minutes)
            }
            for ((view, row) in CalendarView.entries.zip(case.list("views"))) {
                val shown = view.days(current, firstDay)
                val (ends, next, previous) = row.jsonArray
                compare(
                    "$view", listOf(ends.line, next.string, previous.string),
                    listOf("${shown.first()} ${shown.last()} ${shown.size}") + listOf(1, -1).map { "${view.shifted(current, it, firstDay)}" },
                )
            }
            val projects = case.list("projects").map { item ->
                val row = item.jsonArray.map { cell -> cell.takeIf { it != JsonNull }?.string }
                Project(
                    row[0]!!, row[1]!!, Tint.BLUE, status = ProjectStatus.entries.first { it.id == row[2] },
                    start = row[3]?.let(::day), end = row[4]?.let(::day),
                )
            }
            val summaries = LibraryState(projects = projects, tasks = tasks).summaries(current)
            compare(
                "summaries", case.list("summaries").map { it.line },
                summaries.map { "${it.project.id} ${it.done} ${it.total} ${it.health?.name?.lowercase() ?: "-"} ${it.open}" },
            )
            for (row in case.list("sorted")) {
                val (key, ascending, descending) = row.jsonArray
                val sort = ProjectSort.valueOf(key.string.uppercase())
                compare("sorted by $sort", ascending.line, sort.sorted(summaries).joinToString(" ") { it.project.id })
                compare("sorted down by $sort", descending.line, sort.sorted(summaries, true).joinToString(" ") { it.project.id })
            }
            compare("timeline", case["range"]?.line, ProjectTimeline.of(projects, current)?.let { "${it.start} ${it.end} ${it.months.size}" })
        }
        differences.check()
    }

    @Test fun repeatsTasks() {
        val differences = Differences()
        for (case in cases("repeats.json")) {
            val stored = case["repeat"]!!
            val rule = TaskRepeat(
                TaskRepeat.Unit.valueOf(stored["unit"]!!.string.uppercase()), stored["interval"]!!.int,
                stored.list("weekdays").map { DayOfWeek.of(it.int) }.toSet(), stored["monthDay"]?.int,
                stored["from"]!!.string == "completion",
            )
            val next = rule.next(day(case["day"]!!.string), day(case["today"]!!.string))!!
            differences.compare("next", "${case["next"]!!.string} ${case["monthDay"]?.int}", "${next.day} ${next.rule.monthDay}", case)
            differences.compare("label", case["label"]!!.string, rule.label, case)
        }
        differences.check()
    }

    @Test fun filtersTasks() {
        val differences = Differences()
        for (case in cases("filters.json")) {
            val current = day(case["today"]!!.string)
            val stored = case["filter"]!!
            val filter = TaskFilter(
                "f", "Filter", stored.list("projects").map { id -> id.string.takeIf { it != "inbox" } },
                stored.list("tags").map { it.string }, stored.list("priorities").map { Priority.entries[it.int] },
                stored.list("dates").map { TaskFilter.Date.valueOf(it.string.uppercase()) },
                TaskFilter.Status.valueOf(stored["status"]!!.string.uppercase()),
            )
            val tasks = case.list("tasks").mapNotNull(::readTask)
            val projects = case.list("projects").filter { it["deletedAt"] == null }
                .map { Project(it["id"]!!.string, it["name"]!!.string, Tint.BLUE) }
            fun compare(what: String, expected: Any?, actual: Any?) = differences.compare(what, expected, actual, case)
            compare(
                "groups", case.list("groups").map { "${it.jsonArray[0].string}: ${it.jsonArray[1].line}" },
                filter.sections(tasks, current).map { section -> "${section.title}: ${section.tasks.joinToString(" ") { it.id }}" },
            )
            compare("open", case["open"]!!.int, filter.openCount(tasks, current))
            compare("description", case["description"]!!.string, filter.describe(projects))
            val new = case["newTask"]!!
            val draft = filter.newTask(current)
            compare(
                "new task", listOf(new["projectId"]?.string, new.list("tags").map { it.string }, new["dueToday"]!!.jsonPrimitive.boolean),
                listOf(draft.projectId, draft.tags, draft.schedule.day == current),
            )
        }
        differences.check()
    }

    @Test fun remindsAtTheSameTimes() {
        val differences = Differences()
        val kinds = mapOf(ReminderMoment.Kind.START to "schedule", ReminderMoment.Kind.DUE to "due", ReminderMoment.Kind.DAY to "day")
        for (case in cases("reminders.json")) {
            val zone = case["zone"]!!.zone
            val current = Instant.ofEpochMilli(case["now"]!!.long)
            val (timed, allDay) = case.list("defaults").map { cell -> cell.takeIf { it != JsonNull }?.int }
            val tasks = case.list("tasks").map { item ->
                val start = item["schedule"]?.get("start")?.long
                val moment = if (start != null) ReminderMoment(Instant.ofEpochMilli(start), ReminderMoment.Kind.START) else {
                    item["dueDate"]?.let { ReminderMoment.due(day(it.string), item["dueTime"]?.let { time -> LocalTime.parse(time.string) }, zone) }
                }
                RemindedTask(
                    item["id"]!!.string, item["title"]!!.string,
                    item["status"]!!.string in setOf("todo", "doing") && item["deletedAt"] == null,
                    moment, item["reminders"]?.jsonArray?.map { it.int },
                )
            }
            val reminders = Reminders(tasks, ReminderDefaults(timed, allDay))
            fun compare(what: String, expected: Any?, actual: Any?) = differences.compare(what, expected, actual, case)
            fun lines(key: String) = case.list(key).map { (it as? JsonPrimitive)?.contentOrDash() ?: it.line }
            compare("moments", lines("anchors"), tasks.map { task -> task.moment?.let { "${it.at.toEpochMilli()} ${kinds[it.kind]}" } ?: "-" })
            compare("upcoming", lines("upcoming"), tasks.map { "${reminders.isAhead(it, current)}" })
            compare("choices", lines("choices"), tasks.map { reminders.choices(it.moment?.kind, it.reminders).joinToString(" ") })
            compare("entries", lines("entries"), reminders.entries(current, 6).map { "${it.id} ${it.title} ${it.body} ${it.at.toEpochMilli()}" })
            compare("recent", lines("recent"), reminders.recent(current).map { "${it.id} ${it.taskId} ${it.title} ${it.at.toEpochMilli()} ${it.label}" })
            compare("times", lines("times"), tasks.mapNotNull { it.moment }.map { Reminders.time(it.at, current, zone) })
            val ids = lines("ids")
            compare("outdated", lines("stale"), reminders.outdated(ids, current))
            compare("snoozed", lines("snoozed"), ids.filter { id -> Reminders.Snooze.of(id)?.let(reminders::isCurrent) == true })
        }
        differences.check()
    }
    private fun JsonElement.contentOrDash() = if (this == JsonNull) "-" else string
}
