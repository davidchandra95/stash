package local.stash.model

import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/** What reminders count back from. */
data class ReminderMoment(val at: Instant, val kind: Kind) {
    enum class Kind {
        /** When work on the task starts. */
        START,
        /** A deadline with a time. */
        DUE,
        /** A day without a time, which reminds in the morning. */
        DAY,
    }
    companion object {
        private val morning = LocalTime.of(9, 0)
        /** For a deadline. A time that the clocks skip moves later, and one that comes twice is the first. */
        fun due(day: LocalDate, time: LocalTime?, zone: ZoneId) =
            ReminderMoment(ZonedDateTime.of(day, time ?: morning, zone).toInstant(), if (time == null) Kind.DAY else Kind.DUE)
    }
}

/** Minutes before a task that has no reminders of its own. Null is none. */
data class ReminderDefaults(val timed: Int? = 0, val allDay: Int? = 0) {
    internal fun of(kind: ReminderMoment.Kind) = listOfNotNull(if (kind == ReminderMoment.Kind.DAY) allDay else timed)
}

/** The parts of a task that reminders need. */
data class RemindedTask(
    val id: String,
    val title: String,
    /** Neither finished nor deleted. */
    val isOpen: Boolean,
    val moment: ReminderMoment?,
    /** Minutes before the moment. Null uses the defaults, and an empty list turns them off. */
    val reminders: List<Int>?,
)

/**
 * Works out which notifications should be waiting. The system holds what is scheduled, so nothing here tracks
 * delivery: only future times are scheduled, and a snooze is a waiting notification. A port of
 * `src/projects/reminders.ts`, with the same IDs.
 */
class Reminders(private val tasks: List<RemindedTask>, private val defaults: ReminderDefaults = ReminderDefaults()) {
    data class Entry(val id: String, val title: String, val body: String, val at: Instant, val taskId: String, val moment: Instant)
    data class Recent(val id: String, val taskId: String, val title: String, val at: Instant, val label: String)
    data class Snooze(val id: String, val taskId: String, val moment: Instant, val until: Instant) {
        companion object {
            /** Null for other notifications. */
            fun of(id: String): Snooze? {
                if (!id.startsWith(SNOOZE)) return null
                val parts = id.removePrefix(SNOOZE).split('.')
                val moment = parts.getOrNull(1)?.toLongOrNull()
                val until = parts.getOrNull(2)?.toLongOrNull()
                if (parts[0].isEmpty() || moment == null || until == null) return null
                return Snooze(id, parts[0], Instant.ofEpochMilli(moment), Instant.ofEpochMilli(until))
            }
        }
    }

    private class Planned(val task: RemindedTask, val moment: ReminderMoment, val minutes: Int) {
        val at: Instant = moment.at - Duration.ofMinutes(minutes.toLong())
        val id get() = "$TASK${task.id}.$minutes.${moment.at.toEpochMilli()}"
    }
    private fun planned(task: RemindedTask): List<Planned> {
        if (!task.isOpen || task.moment == null) return emptyList()
        return (task.reminders ?: defaults.of(task.moment.kind)).map { Planned(task, task.moment, it) }
    }

    /** Whether the task will still remind, for its indicator. */
    fun isAhead(task: RemindedTask, now: Instant): Boolean = planned(task).any { it.at > now }

    /** The soonest future reminders. The rest are scheduled later, as these go off. */
    fun entries(now: Instant, limit: Int = MAX_WAITING): List<Entry> =
        tasks.flatMap(::planned).filter { it.at > now }.sortedBy { it.at }.take(maxOf(0, limit))
            .map { Entry(it.id, it.task.title, body(it.minutes, it.moment.kind), it.at, it.task.id, it.moment.at) }

    /** Waiting reminders whose time has passed without delivery, for a task that has since changed. */
    fun outdated(ids: List<String>, now: Instant): List<String> {
        val current = tasks.flatMap(::planned).map { it.id }.toSet()
        return ids.filter { id ->
            val parts = id.removePrefix(TASK).split('.')
            val minutes = parts.getOrNull(1)?.toLongOrNull()
            val moment = parts.getOrNull(2)?.toLongOrNull()
            id.startsWith(TASK) && minutes != null && moment != null && id !in current &&
                Instant.ofEpochMilli(moment) - Duration.ofMinutes(minutes) <= now
        }
    }
    /** A snooze ends early when its task is finished or moved, or its reminders are turned off. */
    fun isCurrent(snooze: Snooze): Boolean =
        tasks.any { it.id == snooze.taskId && it.moment?.at == snooze.moment && planned(it).isNotEmpty() }

    /**
     * Times that have passed in the last week for open tasks, newest first. They come from the tasks as they
     * are now, because the system can't report everything it delivered.
     */
    fun recent(now: Instant): List<Recent> {
        val since = now - Duration.ofDays(RECENT_DAYS)
        return tasks.flatMap(::planned).filter { it.at > since && it.at <= now }
            .sortedWith(compareByDescending<Planned> { it.at }.thenBy { it.id })
            .map { Recent(it.id, it.task.id, it.task.title, it.at, label(it.minutes, it.moment.kind)) }
    }

    /** The choices for a task, with any saved value the usual ones leave out. */
    fun choices(kind: ReminderMoment.Kind?, reminders: List<Int>?): List<Int> {
        val usual = if (kind == ReminderMoment.Kind.DAY) dayChoices else timedChoices
        return (usual + (reminders ?: defaults.of(kind ?: ReminderMoment.Kind.DUE))).distinct().sorted()
    }

    companion object {
        const val MAX_REMINDERS = 5
        /** How many notifications wait at once. The Mac allows no more, and both apps do the same. */
        const val MAX_WAITING = 64
        private const val RECENT_DAYS = 7L
        private const val TASK = "stash.task."
        private const val SNOOZE = "stash.snooze."
        private val timedChoices = listOf(0, 5, 15, 30, 60, 120, 1440, 2880, 10080)
        private val dayChoices = listOf(0, 1440, 2880, 10080)

        private fun amount(minutes: Int): String {
            val (size, unit) = listOf(10080 to "week", 1440 to "day", 60 to "hour", 1 to "minute").first { minutes % it.first == 0 }
            val count = minutes / size
            return "$count $unit${if (count == 1) "" else "s"}"
        }
        /** "15 minutes before". */
        fun label(minutes: Int, kind: ReminderMoment.Kind): String = when {
            minutes != 0 -> "${amount(minutes)} before"
            kind == ReminderMoment.Kind.DAY -> "On the day"
            kind == ReminderMoment.Kind.START -> "When it starts"
            else -> "At due time"
        }
        /** The notification's text, such as "Starts in 15 minutes". */
        fun body(minutes: Int, kind: ReminderMoment.Kind): String {
            val verb = if (kind == ReminderMoment.Kind.START) "Starts" else "Due"
            return when {
                minutes != 0 -> "$verb in ${amount(minutes)}"
                kind == ReminderMoment.Kind.DAY -> "Due today"
                else -> "$verb now"
            }
        }
        private val clock = DateTimeFormatter.ofPattern("HH:mm", Locale.US)
        private val thisYear = DateTimeFormatter.ofPattern("MMM d", Locale.US)
        private val otherYear = DateTimeFormatter.ofPattern("MMM d, yyyy", Locale.US)
        /** "Today, 14:00" or "Nov 10, 14:00". */
        fun time(at: Instant, now: Instant, zone: ZoneId): String {
            val local = at.atZone(zone)
            val today = now.atZone(zone).toLocalDate()
            val day = when {
                local.toLocalDate() == today -> "Today"
                local.year == today.year -> local.format(thisYear)
                else -> local.format(otherYear)
            }
            return "$day, ${local.format(clock)}"
        }
    }
}
