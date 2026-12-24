package local.stash.app

import android.content.SharedPreferences
import androidx.compose.runtime.*
import java.time.DayOfWeek
import java.time.LocalDate
import local.stash.model.*

internal val habitRepeats = listOf(
    HabitFrequency.Daily,
    HabitFrequency.Weekdays(DayOfWeek.entries.take(5).toSet()),
    HabitFrequency.Weekly(3),
)
internal val habitTimes = listOf(null, "7:00", "9:00", "13:00", "20:00")

/** The shared habit record carries its color and frequency. These two phone choices have no shared fields. */
internal data class HabitOptions(val notebook: String? = null, val reminder: String? = null)

internal class HabitNavigation(private val saved: SharedPreferences) {
    var openId by mutableStateOf<String?>(null)
    var activity by mutableStateOf(saved.getBoolean("showActivity", false))
        private set
    fun showActivity(value: Boolean) {
        activity = value
        saved.edit().putBoolean("showActivity", value).apply()
    }

    private val local = mutableStateMapOf<String, HabitOptions>()
    fun options(id: String) = local[id] ?: HabitOptions(saved.getString("habitBook:$id", null), saved.getString("habitTime:$id", null))
    fun set(id: String, options: HabitOptions) {
        local[id] = options
        saved.edit().putString("habitBook:$id", options.notebook).putString("habitTime:$id", options.reminder).apply()
    }
}

internal fun AppState.deleteHabit(id: String) {
    val restore = library.deleteHabit(id) ?: return
    val local = habits.options(id)
    habits.set(id, HabitOptions())
    habits.openId = null
    say("Habit deleted") {
        if (library.state.habit(id) == null) {
            restore()
            habits.set(id, local)
            reminders.refresh()
        }
    }
}

internal fun AppState.toggleHabit(habit: Habit, day: LocalDate) {
    library.setCheckIn(habit.id, day, LocalDate.now()) { it.copy(isDone = !it.isDone) }
}

internal fun Habit.canCheck(day: LocalDate, today: LocalDate) = !isArchived && day in start..today

internal fun habitWeek(today: LocalDate) = List(7) { today.minusDays(6L - it) }
