package local.stash.app

import java.time.DayOfWeek
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import local.stash.model.startOfWeek
import local.stash.model.HabitFrequency
import local.stash.model.LibraryState
import local.stash.model.RemindedTask
import local.stash.model.ReminderDefaults
import local.stash.model.Reminders

internal data class Alert(
    val id: String, val target: String, val title: String, val body: String, val at: Instant,
    val moment: Instant, val habit: Boolean = false,
) {
    val snoozeKey get() = "stash.${if (habit) "habitSnooze" else "snooze"}.$target.${moment.toEpochMilli()}."
    fun snoozed(until: Instant) = copy(id = snoozeKey + until.toEpochMilli(), at = until, body = "Snoozed reminder")
}

internal data class ReminderPlan(
    val waiting: List<Alert> = emptyList(), val ready: List<Alert> = emptyList(),
    val recent: List<Alert> = emptyList(), val ahead: Set<String> = emptySet(),
    val snoozes: List<Alert> = emptyList(), val valid: Set<String> = emptySet(),
    val deferred: Set<String> = emptySet(),
)

internal data class SnoozeChange(val id: String, val minutes: Int?) // null cancels

/** Only an alert queued before its time can ring. A late alarm is checked against the current library first. */
internal fun reminderPlan(
    tasks: List<RemindedTask>, defaults: ReminderDefaults, state: LibraryState, times: Map<String, LocalTime>,
    now: Instant, zone: ZoneId, pending: Set<String>, posted: Set<String>, change: SnoozeChange? = null,
    deferred: Set<String> = emptySet(),
): ReminderPlan {
    val today = now.atZone(zone).toLocalDate()
    val tomorrow = today.plusDays(1).atStartOfDay(zone).toInstant()
    val since = now - Duration.ofDays(7)
    // A snooze from the oldest visible row can still be waiting after that row leaves Recent.
    val alerts = Reminders(tasks, defaults).entries(since.minus(Duration.ofDays(1)), Int.MAX_VALUE).mapTo(mutableListOf()) {
        Alert(it.id, it.taskId, it.title, it.body, it.at, it.moment)
    }
    for (habit in state.habits) {
        val time = times[habit.id] ?: continue
        if (habit.isArchived) continue
        val weekly = habit.frequency as? HabitFrequency.Weekly
        val checks = state.checkIns[habit.id].orEmpty()
        // Keep recent occurrences to validate late alarms and snoozes, plus the next due day.
        val end = maxOf(today, habit.start).plusDays(7)
        var day = maxOf(today.minusDays(7), habit.start)
        while (day <= end) {
            val date = day
            day = day.plusDays(1)
            if (!habit.isDue(date) || checks[date]?.isDone == true) continue
            if (weekly != null) {
                val monday = date.startOfWeek(DayOfWeek.MONDAY)
                if ((0L..6L).count { checks[monday.plusDays(it)]?.isDone == true } >= weekly.times) continue
            }
            val at = date.atTime(time).atZone(zone).toInstant()
            alerts += Alert("stash.habit.${habit.id}.${at.toEpochMilli()}", habit.id, habit.name, "Habit reminder", at, at, true)
            if (at > now) break
        }
    }

    val byMoment = alerts.associateBy { it.snoozeKey }
    val snoozes = (pending + posted).mapNotNull { id ->
        val original = byMoment[id.substringBeforeLast('.') + "."] ?: return@mapNotNull null
        val until = id.substringAfterLast('.').toLongOrNull() ?: return@mapNotNull null
        original.snoozed(Instant.ofEpochMilli(until))
    }.toMutableList()
    val source = change?.let { action -> (alerts + snoozes).find { it.id == action.id } }
    if (source != null) {
        snoozes.removeAll { it.snoozeKey == source.snoozeKey }
        change.minutes?.let {
            snoozes += source.snoozed(maxOf(now, source.at).plusSeconds(it * 60L))
        }
    }
    // Once the next occurrence rings, a snooze from yesterday must not alert again.
    val latestHabit = alerts.filter { it.habit && it.at <= now }.associateBy { it.target }
    snoozes.removeAll { it.habit && latestHabit[it.target]?.let { latest -> latest.moment > it.moment } == true }
    val active = snoozes.filter { it.at > now }
    // Snoozing an upcoming alert postpones only that offset. Cancel restores it until its original time.
    val postponed = alerts.filter { alert ->
        alert.at > now && (alert.id == source?.id || alert.id in deferred) &&
            active.any { it.snoozeKey == alert.snoozeKey }
    }.map { it.id }.toSet()
    val future = alerts.filter { it.at > now && it.id !in postponed }.sortedBy { it.at }
    val waiting = (active + future.take((Reminders.MAX_WAITING - active.size).coerceAtLeast(0))).sortedBy { it.at }
    val due = (alerts + snoozes).filter { it.at <= now && it.id != change?.id }
    val recent = alerts.filter { it.at > since && it.at < tomorrow && (!it.habit || it.at.atZone(zone).toLocalDate() == today) }
        .let { rows ->
            rows.filter { it.at <= now }.sortedByDescending { it.at } + rows.filter { it.at > now }.sortedBy { it.at }
        }
    // A snooze and another explicit offset can reach the same task at the same instant.
    val ready = due.filter { it.id in pending }.distinctBy { Triple(it.habit, it.target, it.at.toEpochMilli()) }
    return ReminderPlan(waiting, ready, recent,
        (future + active).filterNot { it.habit }.map { it.target }.toSet(), active, due.map { it.id }.toSet(), postponed)
}
