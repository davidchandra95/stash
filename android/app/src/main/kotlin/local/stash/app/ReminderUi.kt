package local.stash.app

import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import java.time.Instant
import java.time.ZoneId
import local.stash.model.Reminders

internal fun AppState.openReminder(id: String, habit: Boolean) {
    val exists = if (habit) library.state.habit(id) != null else library.state.task(id) != null
    if (!exists) return
    reminders.showRecent = false
    leaveNote()
    settings = null
    quickTask = null
    isSearching = false
    taskId = null
    reader = null
    select(if (habit) Tab.Habits else Tab.Tasks, root = true)
    if (habit) {
        habits.showActivity(false)
        habits.openId = id
    } else {
        projects.showProjects(false)
        taskId = id
    }
}

@Composable
private fun enableAction(center: ReminderCenter): () -> Unit {
    val context = LocalContext.current
    return {
        if (center.permission == Permission.BLOCKED) {
            context.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName))
        } else center.enable(true)
    }
}

@Composable
internal fun NotificationsPage(app: AppState) = SettingsLayout(app, "Notifications") {
    val center = app.reminders
    val on = center.permission == Permission.ON
    val enable = enableAction(center)
    val detail = if (center.permission == Permission.BLOCKED) "Blocked in Android settings" else "On this phone"
    Setting("Reminders", detail, Modifier.toggleable(on, role = Role.Switch) {
        if (it) enable() else center.enable(false)
    }) { Switch(on) }
    var choose by remember { mutableStateOf(false) }
    Box {
        Setting("Timed tasks", null, Modifier.clickable(role = Role.Button) { choose = true }) {
            BasicText(listOfNotNull(center.timed).reminderLabel, style = StashType.button.copy(color = LocalStashColors.current.secondary))
            Icon(R.drawable.ic_chevron_right, StashSize.disclosure, LocalStashColors.current.secondary)
        }
        if (choose) Menu({ choose = false }) {
            for ((minutes, label) in reminderChoices) MenuItem(label, isChosen = minutes.singleOrNull() == center.timed) {
                center.setTimedDefault(minutes.singleOrNull())
                choose = false
            }
        }
    }
}

@Composable
internal fun ReminderPermission(app: AppState) {
    val center = app.reminders
    if (center.permission == Permission.ON) return
    val blocked = center.permission == Permission.BLOCKED
    Row(Modifier.fillMaxWidth().padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
        BasicText(if (blocked) "Notifications blocked" else "Reminders off on this phone",
            Modifier.weight(1f), StashType.small.copy(color = LocalStashColors.current.secondary))
        Pill(if (blocked) "Open Settings" else "Turn on", onClick = enableAction(center))
    }
}

@Composable
internal fun ReminderBell(app: AppState) {
    Box {
        IconButton(R.drawable.ic_bell, if (app.reminders.unread) "Recent reminders, new" else "Recent reminders") { app.reminders.showRecent = true }
        if (app.reminders.unread) Box(Modifier.align(Alignment.TopEnd).offset((-9).dp, 9.dp).size(9.dp)
            .background(LocalStashColors.current.danger, CircleShape))
    }
}

@Composable
internal fun RecentReminders(app: AppState, close: () -> Unit) {
    val center = app.reminders
    val colors = LocalStashColors.current
    LaunchedEffect(center) { center.refresh() }
    LaunchedEffect(center.plan.recent) { center.markSeen() }
    TaskSheet("Recent reminders", close) {
        ReminderPermission(app)
        val now = Instant.now()
        val zone = ZoneId.systemDefault()
        if (center.plan.recent.isEmpty()) BasicText("No reminders.", Modifier.padding(StashSize.menuPadding), StashType.message.copy(color = colors.secondary))
        for (alert in center.plan.recent) {
            Line()
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Column(Modifier.weight(1f).clickable(role = Role.Button) {
                    close()
                    app.openReminder(alert.target, alert.habit)
                }.padding(vertical = 12.dp)) {
                    BasicText(alert.title, style = StashType.resultTitle.copy(color = colors.ink))
                    BasicText(Reminders.time(alert.at, now, zone), style = StashType.small.copy(
                        color = if (alert.at <= now) colors.danger else colors.secondary))
                }
                if (center.permission == Permission.ON) {
                    val active = center.plan.snoozes.find { it.snoozeKey == alert.snoozeKey }
                    if (active == null) Pill("Snooze") {
                        center.refresh(SnoozeChange(alert.id, 10))
                        close()
                        val until = Reminders.time(maxOf(now, alert.at).plusSeconds(600), now, zone)
                        app.say("Snoozed until " + until.removePrefix("Today, "))
                    } else Pill("Cancel snooze") { center.refresh(SnoozeChange(active.id, null)) }
                }
            }
        }
    }
}

@Composable
internal fun SnoozeRow(app: AppState, id: String, habit: Boolean) {
    for (alert in app.reminders.plan.snoozes.filter { it.target == id && it.habit == habit }) {
        Setting("Snoozed until", Reminders.time(alert.at, Instant.now(), ZoneId.systemDefault())) {
            Pill("Cancel") { app.reminders.refresh(SnoozeChange(alert.id, null)) }
        }
    }
}
