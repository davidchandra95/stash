package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.snapping.SnapPosition
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.stash.model.*

@Composable
internal fun ProjectPage(app: AppState, state: LibraryState, id: String) {
    val project = state.project(id)
    if (project == null) {
        LaunchedEffect(id) { app.closeProject(id); app.say("This project was deleted") }
        return
    }
    val colors = LocalStashColors.current
    val today = currentDay()
    val tasks = remember(state.tasks, id) { state.tasksIn(id) }
    val groups = remember(tasks) { tasks.groupBy { it.stage } }
    val board = app.projects.board
    val counts = LocalAppearance.current.value.counts
    var menu by rememberSaveable { mutableStateOf(false) }
    var linking by rememberSaveable { mutableStateOf(false) }
    var dateId by rememberSaveable { mutableStateOf<String?>(null) }
    val links = app.projects.notes(id)
    val linked = remember(links, state.notes) { links.mapNotNull(state::readableNote).sortedByDescending { it.updated } }
    val list = rememberLazyListState()
    val columns = rememberLazyListState()
    val drag = remember(board, id) { ProjectDrag(board, list, columns) }
    @Composable fun row(task: TaskItem, index: Int, last: Boolean) {
        ProjectTask(drag, task, index, last) {
            TaskRow(app, state, task, today, true, drag) { dateId = task.id }
        }
    }

    Column(Modifier.fillMaxSize()) {
        Bar(null, onBack = app::goBack) {
            Spacer(Modifier.weight(1f))
            Row(Modifier.background(colors.fill, RoundedCornerShape(12.dp)).padding(3.dp)) {
                for (choice in listOf(false, true)) {
                    val active = choice == board
                    val shape = RoundedCornerShape(9.dp)
                    val selected = if (active) Modifier.shadow(2.dp, shape).background(if (colors.isDark) colors.pressed else colors.background)
                        else Modifier
                    Box(Modifier.then(selected).clip(shape).selectable(active, role = Role.Tab) { app.projects.showBoard(choice) }
                        .heightIn(min = 36.dp).padding(horizontal = 12.dp), Alignment.Center) {
                        BasicText(if (choice) "Board" else "List", style = StashType.button.copy(
                            color = if (active) colors.ink else colors.secondary, fontSize = 15.sp))
                    }
                }
            }
            Box {
                IconButton(R.drawable.ic_ellipsis, "Project actions") { menu = true }
                if (menu) ProjectActions(app, state, project) { menu = false }
            }
        }
        Box(Modifier.fillMaxSize().projectGestures(drag, app)) {
            LazyColumn(Modifier.fillMaxSize(), state = list, contentPadding = PaddingValues(bottom = 108.dp)) {
                item("project") {
                    Column(Modifier.padding(horizontal = 18.dp, vertical = 4.dp)) {
                        ProjectSummaryHeader(app, state, project, tasks, today)
                    }
                }
                if (board) item("board") {
                    BoxWithConstraints(Modifier.fillMaxWidth()) {
                        val width = ((maxWidth - 36.dp) * .82f).coerceIn(218.dp, 320.dp)
                        LazyRow(Modifier.fillMaxWidth(), state = columns, horizontalArrangement = Arrangement.spacedBy(12.dp),
                            contentPadding = PaddingValues(horizontal = 18.dp),
                            flingBehavior = rememberSnapFlingBehavior(columns, SnapPosition.Start)) {
                            items(TaskStage.entries, key = { it.name }) { stage ->
                                val rows = groups[stage].orEmpty()
                                val shape = RoundedCornerShape(20.dp)
                                val active = stage == drag.target?.stage
                                DisposableEffect(drag, stage) { onDispose { drag.lanes.remove(stage) } }
                                Column(Modifier.width(width).heightIn(min = 240.dp).onGloballyPositioned { drag.lanes[stage] = it }
                                    .background(colors.fill, shape).border(2.dp, if (active) colors.accent else Color.Transparent, shape)
                                    .padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Row(Modifier.padding(start = 4.dp, top = 2.dp, bottom = 2.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                                        BasicText(stage.label, style = StashType.button.copy(color = colors.ink))
                                        if (counts) BasicText(rows.size.toString(), style = StashType.medium.copy(color = colors.secondary))
                                    }
                                    if (active && rows.isEmpty()) Spacer(Modifier.fillMaxWidth().height(2.dp).background(colors.accent))
                                    rows.forEachIndexed { index, task -> key(task.id) { row(task, index, index == rows.lastIndex) } }
                                }
                            }
                        }
                    }
                } else if (tasks.isEmpty()) item {
                    Column(Modifier.fillMaxWidth().padding(vertical = 34.dp), Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally) {
                        BasicText("No tasks yet", style = StashType.section.copy(color = colors.ink))
                        BasicText("Add the first one.", style = StashType.body.copy(color = colors.secondary))
                    }
                } else for (stage in TaskStage.entries) {
                    val rows = groups[stage].orEmpty()
                    itemsIndexed(rows, key = { _, task -> "task:${task.id}" }) { index, task ->
                        Box(Modifier.padding(horizontal = 18.dp)) { row(task, index, index == rows.lastIndex) }
                    }
                }
                item("notes") {
                    Column(Modifier.padding(horizontal = 18.dp)) {
                        Heading("Notes", "Link a note") { linking = true }
                        if (linked.isEmpty()) BasicText("No linked notes.", style = StashType.body.copy(color = colors.secondary))
                    }
                }
                items(linked, key = { "note:${it.id}" }) { note ->
                    Row(Modifier.padding(horizontal = 18.dp), verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.weight(1f)) { NoteRow(app, state, note) }
                        IconButton(R.drawable.ic_x, "Unlink ${note.displayTitle}") {
                            app.projects.link(id, links - note.id)
                            app.say("Note unlinked") { app.projects.link(id, app.projects.notes(id) + note.id) }
                        }
                    }
                }
            }
            AddButton("Add task to this project", Modifier.align(Alignment.BottomEnd)) { app.startTask(projectId = id) }
            DragPreview(drag)
        }
    }
    if (linking) LinkProjectNote(app, state, id, links) { linking = false }
    dateId?.let { state.task(it) }?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
}

@Composable
private fun LinkProjectNote(app: AppState, state: LibraryState, id: String, links: Set<String>, close: () -> Unit) {
    val colors = LocalStashColors.current
    var query by rememberSaveable { mutableStateOf("") }
    TaskSheet("Link a note", close) {
        Field(query, "Search notes", Modifier.fillMaxWidth().background(colors.fill, RoundedCornerShape(14.dp))
            .padding(horizontal = 14.dp)) { query = it }
        BasicText("Links to this project are saved on this device.", Modifier.padding(vertical = 10.dp),
            StashType.small.copy(color = colors.secondary))
        val choices = remember(state.notes, query, links) {
            state.recentNotes.filter { !it.isLinked && it.id !in links && it.displayTitle.contains(query.trim(), ignoreCase = true) }
        }
        NoteChoices(state, choices, Modifier.fillMaxWidth().heightIn(max = 420.dp)) { note ->
            app.projects.link(id, links + note.id)
            close()
        }
    }
}
