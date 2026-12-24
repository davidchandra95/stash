package local.stash.app

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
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
        needsApiKey -> "Sync paused"
        problem != null -> "Couldn’t sync"
        last == null -> "Not synced yet"
        else -> "Synced " + ago(last).replaceFirstChar { it.lowercase() }
    }
}

@Composable
fun SyncPage(app: AppState) {
    val sync by app.storage.sync.collectAsState()
    var editing by rememberSaveable { mutableStateOf(false) }
    val colors = LocalStashColors.current
    LaunchedEffect(Unit) {
        // Only the number of waiting changes, which the next sync counts again.
        try { app.storage.refreshSync() } catch (error: StorageError) { System.err.println("Sync status: $error") }
    }
    SettingsLayout(app, "Sync") {
        if (!sync.isConnected) {
            BasicText(
                "Connect to your own sync server. Choose Sync now when you’re ready to sync your notes, tasks, projects and habits.",
                Modifier.padding(bottom = 18.dp), StashType.body.copy(color = colors.secondary),
            )
            ConnectionForm(app.storage) {}
            return@SettingsLayout
        }
        Setting("Your server", sync.server.removePrefix("https://")) {
            NoticeButton(if (editing) "Cancel" else "Edit connection", enabled = !sync.isRunning) { editing = !editing }
        }
        if (editing) {
            ConnectionForm(app.storage) { editing = false }
            return@SettingsLayout
        }
        val isAutomatic = sync.minutes > 0
        Setting(
            "Sync automatically", "Every ${if (isAutomatic) sync.minutes else USUAL_MINUTES} minutes while the app is open, once you pause",
            Modifier.toggleable(isAutomatic, role = Role.Switch) { app.storage.setAutomaticSync(if (it) USUAL_MINUTES else 0) },
        ) { Switch(isAutomatic) }
        val waiting = if (sync.pending == 0 || sync.isRunning) null else "${sync.pending} ${if (sync.pending == 1) "change" else "changes"} to send"
        Setting(sync.summary, waiting) { NoticeButton("Sync now", enabled = !sync.isRunning, isPrimary = true, onClick = app::sync) }
        Column(Modifier.padding(top = 10.dp).semantics { liveRegion = LiveRegionMode.Polite }, Arrangement.spacedBy(10.dp)) {
            sync.problem?.let { BasicText(it, style = StashType.message.copy(color = colors.danger)) }
            for (warning in sync.warnings) BasicText(warning, style = StashType.body.copy(color = colors.ink))
        }
    }
}

@Composable
private fun ConnectionForm(storage: Storage, onDone: () -> Unit) {
    val colors = LocalStashColors.current
    val scope = rememberCoroutineScope()
    var server by rememberSaveable { mutableStateOf(storage.sync.value.server) }
    // Never fill the field from storage or save the draft in Android's saved state.
    var apiKey by remember { mutableStateOf("") }
    var isBusy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val canSubmit = !isBusy && server.isNotBlank() && apiKey.isNotBlank()
    fun submit() {
        if (!canSubmit || isBusy) return
        isBusy = true
        problem = null
        scope.launch {
            try {
                storage.connect(server, apiKey)
                apiKey = ""
                onDone()
            } catch (stopped: CancellationException) {
                throw stopped
            } catch (error: StorageError) {
                problem = error.message
            } finally {
                isBusy = false
            }
        }
    }
    val box = Modifier.fieldSurface(colors)
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Labeled("Server URL") {
            Field(server, "https://stash.example.com", box, ImeAction.Next, type = KeyboardType.Uri, enabled = !isBusy) {
                server = it
                problem = null
            }
        }
        Labeled("API key") {
            Field(apiKey, "64-character API key", box, ImeAction.Go, ::submit, KeyboardType.Password, enabled = !isBusy) {
                apiKey = it
                problem = null
            }
        }
        problem?.let { BasicText(it, Modifier.semantics { liveRegion = LiveRegionMode.Assertive }, StashType.message.copy(color = colors.danger)) }
        NoticeButton(if (isBusy) "Connecting…" else "Connect", canSubmit, isPrimary = true, onClick = ::submit)
        BasicText("Your API key is stored encrypted on this phone.", style = StashType.small.copy(color = colors.secondary))
    }
}
@Composable
private fun Labeled(label: String, field: @Composable () -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
    BasicText(label, style = StashType.propertyLabel.copy(color = LocalStashColors.current.secondary))
    field()
}
