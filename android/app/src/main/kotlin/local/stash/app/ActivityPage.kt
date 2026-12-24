package local.stash.app

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.key.*
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import local.stash.model.*
import local.stash.storage.StorageError

internal const val ACTIVITY_WEEKS = 18

internal class PhoneActivity(state: LibraryState, today: LocalDate, zone: ZoneId = ZoneId.systemDefault()) {
    val activity = state.activity(zone)
    val grid = ActivityGrid(activity, ActivitySource.ALL, ACTIVITY_WEEKS, today)
    val finished = state.tasks.filter { it.isDone }.sortedByDescending { it.completed }
    private val recent = state.recentNotes.filterNot { it.isLinked }
    val written = recent.take(4)
    val notesThisWeek = recent.count { it.updated.atZone(zone).toLocalDate() in today.minusDays(6)..today }
}

/** One focusable graphic, with a single readout for touch and keyboard navigation. */
internal fun ActivityGrid.at(x: Float, y: Float): LocalDate? {
    if (x !in 0f..1f || y !in 0f..1f) return null
    val column = (x * ACTIVITY_WEEKS).toInt()
    val weekday = DayOfWeek.entries.getOrNull((y * 7).toInt()) ?: return null
    return day(column, weekday)
}

@Composable
internal fun ActivityPage(app: AppState, state: LibraryState, today: LocalDate) {
    val colors = LocalStashColors.current
    var dateId by rememberSaveable { mutableStateOf<String?>(null) }
    dateId?.let { state.task(it) }?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
    val summary by produceState<PhoneActivity?>(null, state, today) {
        val days = try {
            app.storage.noteActivity()
        } catch (error: StorageError) {
            app.say("Could not refresh note activity.")
            state.noteDays
        }
        value = withContext(Dispatchers.Default) { PhoneActivity(state.copy(noteDays = days), today) }
    }
    val data = summary ?: return
    var allTasks by rememberSaveable { mutableStateOf(false) }
    LazyColumn(Modifier.fillMaxSize(), state = rememberTabList(), contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 52.dp),
        horizontalAlignment = Alignment.CenterHorizontally) {
        item {
            StatPair(data.notesThisWeek, if (data.notesThisWeek == 1) "note this week" else "notes this week",
                data.finished.size, if (data.finished.size == 1) "task finished" else "tasks finished")
            BasicText("Last 18 weeks", Modifier.fillMaxWidth().semantics { heading() }, StashType.section.copy(color = colors.ink))
        }
        item { HeatMap(data, today) }
        item {
            val action = if (data.finished.size <= 4) null else if (allTasks) "Show less" else "Show all"
            val count = data.finished.size.takeIf { it > 0 && LocalAppearance.current.value.counts }
            Heading("Recently finished", action, count = count) {
                allTasks = !allTasks
            }
            if (data.finished.isEmpty()) EmptyActivity("No finished tasks yet.")
        }
        items(if (allTasks) data.finished else data.finished.take(4), key = { "task:${it.id}" }) { task ->
            TaskRow(app, state, task, today, showDate = true) { dateId = task.id }
        }
        item {
            Heading("Recently written")
            if (data.written.isEmpty()) EmptyActivity("No notes yet.")
        }
        items(data.written, key = { "note:${it.id}" }) { NoteRow(app, state, it) }
    }
}

@Composable
private fun EmptyActivity(text: String) {
    BasicText(text, Modifier.fillMaxWidth().padding(vertical = 8.dp), StashType.small.copy(color = LocalStashColors.current.secondary))
}

@Composable
private fun HeatMap(summary: PhoneActivity, today: LocalDate) {
    val colors = LocalStashColors.current
    val grid = summary.grid
    var selected by rememberSaveable { mutableStateOf<LocalDate?>(null) }
    val date = selected?.takeIf { it in grid.first..today }
    fun read(day: LocalDate) { selected = day.coerceIn(grid.first, today) }
    val label = if (date == null) "Darker squares are busier days. Tap a day for details."
        else "${date.shortDate} · ${summary.activity.describe(date, ActivitySource.ALL)}"
    Column(Modifier.fillMaxWidth()) {
        Canvas(Modifier.padding(vertical = 8.dp).fillMaxWidth().aspectRatio(ACTIVITY_WEEKS / 7f)
            .pointerInput(grid) {
                detectTapGestures { at -> grid.at(at.x / size.width, at.y / size.height)?.let(::read) }
            }.onKeyEvent { event ->
                if (event.type != KeyEventType.KeyDown) return@onKeyEvent false
                val step = when (event.key) {
                    Key.DirectionLeft -> -7L
                    Key.DirectionRight -> 7L
                    Key.DirectionUp -> -1L
                    Key.DirectionDown -> 1L
                    else -> return@onKeyEvent false
                }
                read((date ?: today).plusDays(step))
                true
            }.semantics {
                contentDescription = "Daily activity from ${grid.first.shortDate} to ${today.shortDate}"
                customActions = listOf(
                    CustomAccessibilityAction("Previous day") { read((date ?: today).minusDays(1)); true },
                    CustomAccessibilityAction("Next day") { read((date ?: today).plusDays(1)); true },
                    CustomAccessibilityAction("Today") { read(today); true },
                )
            }.focusable()) {
            val step = size.width / ACTIVITY_WEEKS
            val gap = minOf(4.dp.toPx(), step * .24f)
            val side = step - gap
            val radius = CornerRadius(minOf(4.dp.toPx(), side * .3f))
            val shades = listOf(colors.fill, lerp(colors.background, colors.accent, .26f),
                lerp(colors.background, colors.accent, .50f), lerp(colors.background, colors.accent, .75f), colors.accent)
            for ((index, level) in grid.levels.withIndex()) {
                val corner = Offset(index / 7 * step + gap / 2, index % 7 * step + gap / 2)
                drawRoundRect(shades[level], corner, Size(side, side), radius)
                if (grid.first.plusDays(index.toLong()) == date || date == null && index == grid.levels.lastIndex) {
                    drawRoundRect(colors.ink, corner, Size(side, side), radius, Stroke(1.5.dp.toPx()))
                }
            }
        }
        BasicText(label, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, StashType.small.copy(color = colors.secondary))
    }
}
