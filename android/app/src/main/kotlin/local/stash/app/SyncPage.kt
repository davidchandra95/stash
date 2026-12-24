package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.autofill.ContentType
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import local.stash.storage.Storage
import local.stash.storage.StorageError
import local.stash.storage.SyncState

private const val USUAL_MINUTES = 5

/** "Synced 5 min ago", or what is the case instead. */
val SyncState.summary: String get() {
    val last = lastSync
    return when {
        isRunning -> "Syncing…"
        problem != null -> "Couldn’t sync"
        last == null -> "Not synced yet"
        else -> "Synced " + ago(last).replaceFirstChar { it.lowercase() }
    }
}

@Composable
fun SyncPage(app: AppState) {
    val sync by app.storage.sync.collectAsState()
    var signsIn by rememberSaveable { mutableStateOf(false) }
    val colors = LocalStashColors.current
    LaunchedEffect(Unit) {
        // Only the number of waiting changes, which the next sync counts again.
        try { app.storage.refreshSync() } catch (error: StorageError) { System.err.println("Sync status: $error") }
    }
    SettingsLayout(app, "Sync") {
        if (!sync.isConnected) {
            BasicText(
                "Keep your notes, tasks, projects and habits the same on all your devices, with a server of your own. Nothing is sent until you sync.",
                Modifier.padding(bottom = 18.dp), StashType.body.copy(color = colors.secondary),
            )
            SignInForm(app.storage) {}
            return@SettingsLayout
        }
        Setting("Your server", sync.server.removePrefix("https://")) {
            NoticeButton(if (signsIn) "Cancel" else "Sign in again", enabled = !sync.isRunning) { signsIn = !signsIn }
        }
        if (signsIn) Box(Modifier.padding(bottom = 18.dp)) { SignInForm(app.storage) { signsIn = false } }
        val isAutomatic = sync.minutes > 0
        Setting(
            "Sync automatically", "Every ${if (isAutomatic) sync.minutes else USUAL_MINUTES} minutes while the app is open, once you pause",
            Modifier.toggleable(isAutomatic, role = Role.Switch) { app.storage.setAutomaticSync(if (it) USUAL_MINUTES else 0) },
        ) { Switch(isAutomatic) }
        val waiting = if (sync.pending == 0 || sync.isRunning) null else "${sync.pending} ${if (sync.pending == 1) "change" else "changes"} to send"
        Setting(sync.summary, waiting) { NoticeButton("Sync now", enabled = !sync.isRunning, isPrimary = true, onClick = app::sync) }
        Column(Modifier.padding(top = 10.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp)) {
            sync.problem?.let { BasicText(it, style = StashType.body.copy(color = colors.danger)) }
            for (warning in sync.warnings) BasicText(warning, style = StashType.body.copy(color = colors.ink))
        }
    }
}

@Composable
private fun SignInForm(storage: Storage, onDone: () -> Unit) {
    val colors = LocalStashColors.current
    val scope = rememberCoroutineScope()
    var server by rememberSaveable { mutableStateOf(storage.sync.value.server) }
    var username by rememberSaveable { mutableStateOf("") }
    // Never kept anywhere, not even while the phone turns.
    var secret by remember { mutableStateOf("") }
    var usesToken by rememberSaveable { mutableStateOf(false) }
    var isBusy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val canSubmit = !isBusy && server.isNotBlank() && secret.isNotEmpty() && (usesToken || username.isNotBlank())
    fun submit() {
        if (!canSubmit) return
        isBusy = true
        problem = null
        scope.launch {
            try {
                if (usesToken) storage.connect(server, secret) else storage.signIn(server, username.trim(), secret)
                secret = ""
                onDone()
            } catch (stopped: CancellationException) {
                throw stopped
            } catch (error: Exception) {
                problem = error.message ?: error.toString()
            }
            isBusy = false
        }
    }
    val box = Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.fill).padding(horizontal = 15.dp)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Labeled("Server") { Field(server, "https://stash.example.com", box, ImeAction.Next, type = KeyboardType.Uri, enabled = !isBusy) { server = it } }
        if (!usesToken) Labeled("Username") {
            Field(username, "Username", box, ImeAction.Next, type = KeyboardType.Ascii, autofill = ContentType.Username, enabled = !isBusy) { username = it }
        }
        Labeled(if (usesToken) "Device token" else "Password") {
            Field(
                secret, if (usesToken) "Made on the server" else "Password", box, ImeAction.Go, ::submit, KeyboardType.Password,
                if (usesToken) null else ContentType.Password, !isBusy,
            ) { secret = it }
        }
        problem?.let { BasicText(it, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, StashType.body.copy(color = colors.danger)) }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            NoticeButton(if (isBusy) "Connecting…" else if (usesToken) "Connect" else "Sign in", canSubmit, isPrimary = true, onClick = ::submit)
            NoticeButton(if (usesToken) "Use a password" else "Use a device token", !isBusy) {
                usesToken = !usesToken
                secret = ""
                problem = null
            }
        }
        BasicText(
            if (usesToken) "The token is kept encrypted on this phone." else "Your password isn’t saved. This phone gets a key of its own, which is kept encrypted.",
            style = StashType.small.copy(color = colors.secondary),
        )
    }
}
@Composable
private fun Labeled(label: String, field: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
    BasicText(label, style = StashType.small.copy(color = LocalStashColors.current.secondary))
    field()
}
