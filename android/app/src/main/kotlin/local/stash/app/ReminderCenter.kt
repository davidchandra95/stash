package local.stash.app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.runtime.*
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import local.stash.model.ReminderDefaults
import local.stash.storage.Storage

private const val CHANNEL = "reminders"
private const val SNOOZE = "local.stash.SNOOZE"
internal const val OPEN_REMINDER = "local.stash.OPEN_REMINDER"

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val stash = context.applicationContext as StashApplication
        val change = if (intent.action == SNOOZE) {
            val id = intent.data?.lastPathSegment ?: return
            SnoozeChange(id, intent.getIntExtra("minutes", 10))
        } else null
        val result = goAsync()
        stash.scope.launch {
            try {
                val ready = stash.opening.first { it !is StashApplication.Opening.Loading } as? StashApplication.Opening.Ready
                ready?.app?.reminders?.reconcile(change)
            } finally {
                result.finish()
            }
        }
    }
}

internal enum class Permission { OFF, ASK, BLOCKED, ON }

/** One wakeup for the next batch. On wake or reboot, read current records before showing anything. */
internal class ReminderCenter(
    private val context: Context, private val storage: Storage, private val habits: HabitNavigation,
    private val scope: CoroutineScope,
) {
    private val prefs = context.getSharedPreferences("alarms", Context.MODE_PRIVATE)
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = context.getSystemService(NotificationManager::class.java)
    private val wake = PendingIntent.getBroadcast(context, 0, Intent(context, ReminderReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)
    private val lock = Mutex()

    var plan by mutableStateOf(ReminderPlan())
        private set
    var permission by mutableStateOf(status())
        private set
    var showRecent by mutableStateOf(false)
    var ask by mutableStateOf(false)
    var timed by mutableStateOf(prefs.getInt("timed", 10).takeIf { it >= 0 })
        private set
    private var seen by mutableLongStateOf(prefs.getLong("seen", 0))
    val unread get() = plan.recent.any { it.at.toEpochMilli() > seen && it.at <= Instant.now() }

    init {
        notifications.createNotificationChannel(NotificationChannel(CHANNEL, "Reminders", NotificationManager.IMPORTANCE_HIGH))
        scope.launch {
            storage.shown.distinctUntilChanged { a, b ->
                a.tasks === b.tasks && a.habits === b.habits && a.checkIns === b.checkIns
            }.collect { reconcile() }
        }
    }

    private fun status(): Permission = when {
        !prefs.getBoolean("enabled", true) -> Permission.OFF
        notifications.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE -> Permission.BLOCKED
        notifications.areNotificationsEnabled() -> Permission.ON
        prefs.getBoolean("asked", false) -> Permission.BLOCKED
        else -> Permission.ASK
    }

    fun markSeen() {
        seen = System.currentTimeMillis()
        prefs.edit().putLong("seen", seen).apply()
    }

    fun setTimedDefault(value: Int?) {
        timed = value
        prefs.edit().putInt("timed", value ?: -1).apply()
        refresh()
    }

    fun enable(on: Boolean) {
        prefs.edit().putBoolean("enabled", on).apply()
        permission = status()
        if (permission == Permission.ASK) ask = true
        refresh()
    }

    fun permissionResult() {
        prefs.edit().putBoolean("asked", true).apply()
        refresh()
    }

    fun refresh(change: SnoozeChange? = null) {
        scope.launch { reconcile(change) }
    }

    suspend fun reconcile(change: SnoozeChange? = null) = lock.withLock {
        val zone = ZoneId.systemDefault()
        val tasks = storage.reminderTasks(zone)
        val state = storage.shown.value
        val times = state.habits.mapNotNull { habit ->
            val time = habits.options(habit.id).reminder?.takeIf { it in habitTimes } ?: return@mapNotNull null
            habit.id to LocalTime.parse(time.padStart(5, '0'))
        }.toMap()
        permission = status()
        val enabled = permission == Permission.ON
        val defaults = ReminderDefaults(timed)
        val result = withContext(Dispatchers.IO) {
            val posted = notifications.activeNotifications.filter { it.notification.channelId == CHANNEL }.mapNotNull { it.tag }.toSet()
            val pending = prefs.getStringSet("pending", null).orEmpty()
            val deferred = prefs.getStringSet("deferred", null).orEmpty()
            val now = Instant.now()
            val next = if (enabled) reminderPlan(tasks, defaults, state, times, now, zone, pending, posted, change, deferred)
                else reminderPlan(tasks, defaults, state, times, now, zone, emptySet(), emptySet())
            for (id in posted) if (!enabled || id !in next.valid) notifications.cancel(id, 1)
            if (enabled) for (alert in next.ready) post(alert)
            val waiting = if (enabled) next.waiting else emptyList()
            val ids = waiting.map { it.id }.toSet()
            if (ids != pending || deferred != next.deferred) {
                prefs.edit().putStringSet("pending", ids).putStringSet("deferred", next.deferred).commit()
            }
            schedule(waiting.firstOrNull()?.at)
            next
        }
        plan = result
    }

    private fun schedule(at: Instant?) {
        if (at == null) return alarms.cancel(wake)
        try {
            if (alarms.canScheduleExactAlarms()) {
                alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), wake)
                return
            }
        } catch (_: SecurityException) {
            // Access changed while scheduling. Keep the reminder even if Android delivers it late.
        }
        alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at.toEpochMilli(), wake)
    }

    private fun post(alert: Alert) {
        val uri = Uri.Builder().scheme("stash-reminder").authority(if (alert.habit) "habit" else "task")
        val open = Intent(context, MainActivity::class.java).setAction(OPEN_REMINDER)
            .setData(uri.appendPath(alert.target).build())
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val tap = PendingIntent.getActivity(context, 0, open, PendingIntent.FLAG_IMMUTABLE)
        val builder = Notification.Builder(context, CHANNEL).setSmallIcon(R.drawable.ic_bell)
            .setContentTitle(alert.title).setContentText(alert.body).setContentIntent(tap).setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER).setVisibility(Notification.VISIBILITY_PRIVATE).setOnlyAlertOnce(true)
        for ((minutes, label) in listOf(10 to "10 min", 60 to "1 hour", 1440 to "1 day")) {
            val intent = Intent(context, ReminderReceiver::class.java).setAction(SNOOZE)
                .setData(Uri.Builder().scheme("stash-reminder").authority("snooze").appendPath(alert.id).build())
                .putExtra("minutes", minutes)
            val action = PendingIntent.getBroadcast(context, minutes, intent, PendingIntent.FLAG_IMMUTABLE)
            builder.addAction(Notification.Action.Builder(null, "Snooze $label", action).build())
        }
        try {
            notifications.notify(alert.id, 1, builder.build())
        } catch (_: SecurityException) {
            // Notification permission was revoked while the alarm was firing.
        }
    }
}
