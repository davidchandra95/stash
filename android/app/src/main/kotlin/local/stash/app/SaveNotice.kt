package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import local.stash.storage.Storage

/** Stays above the tabs for as long as something isn't saved. Successful saves are silent. */
@Composable
fun SaveNotice(app: AppState, modifier: Modifier = Modifier) {
    val storage = app.storage
    val problems by storage.problems.collectAsState()
    val library by storage.shown.collectAsState()
    val scope = rememberCoroutineScope()
    val message = problems.message
    val conflict = problems.conflicts.firstOrNull()
    if (message != null) {
        Notice("Not saved. $message", modifier) { NoticeButton("Try again") { scope.launch { storage.retry() } } }
    } else if (conflict != null) {
        val title = library.note(conflict)?.displayTitle ?: "Untitled"
        ConflictNotice(title, modifier) { resolution -> app.resolve(conflict, resolution) }
    }
}

@Composable
private fun ConflictNotice(title: String, modifier: Modifier, resolve: suspend (Storage.Resolution) -> Unit) {
    val scope = rememberCoroutineScope()
    var isBusy by remember(title) { mutableStateOf(false) }
    var problem by remember(title) { mutableStateOf<String?>(null) }
    val text = problem ?: "“$title” was also changed somewhere else. What you wrote is safe. Which version do you want?"
    Notice(text, modifier) {
        val choices = listOf("Keep both" to Storage.Resolution.BOTH, "Keep mine" to Storage.Resolution.MINE, "Keep the other" to Storage.Resolution.THEIRS)
        for ((label, resolution) in choices) NoticeButton(label, enabled = !isBusy) {
            isBusy = true
            scope.launch {
                problem = try {
                    resolve(resolution)
                    null
                } catch (error: Exception) {
                    error.message ?: error.toString()
                }
                isBusy = false
            }
        }
    }
}

@Composable
fun Notice(text: String, modifier: Modifier = Modifier, buttons: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    Column(
        modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 8.dp).clip(RoundedCornerShape(18.dp)).background(colors.fill)
            .padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = 12.dp),
        Arrangement.spacedBy(10.dp),
    ) {
        BasicText(
            text, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, StashType.body.copy(color = colors.ink),
            overflow = TextOverflow.Ellipsis, maxLines = 6,
        )
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { buttons() }
    }
}

@Composable
fun NoticeButton(label: String, enabled: Boolean = true, isPrimary: Boolean = false, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    val filled = isPrimary && enabled
    Box(
        Modifier.clip(StashShape.control).background(if (filled) colors.ink else colors.pressed).clickable(enabled, role = Role.Button, onClick = onClick)
            .heightIn(min = StashSize.control).padding(horizontal = 16.dp),
        Alignment.Center,
    ) {
        BasicText(label, style = StashType.button.copy(color = if (filled) colors.background else if (enabled) colors.ink else colors.secondary))
    }
}
