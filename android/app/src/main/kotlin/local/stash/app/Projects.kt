package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale
import local.stash.model.*

private val monthDay = DateTimeFormatter.ofPattern("d MMM", Locale.US)
private val longDate = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.US)

internal fun LocalDate.projectDate(today: LocalDate): String =
    format(if (this in today.minusMonths(6)..today.plusMonths(6)) monthDay else longDate)

private fun ProjectStatus.icon() = when (this) {
    ProjectStatus.ACTIVE -> R.drawable.ic_circle_play
    ProjectStatus.PLANNED -> R.drawable.ic_circle
    ProjectStatus.ON_HOLD -> R.drawable.ic_circle_pause
    ProjectStatus.DONE -> R.drawable.ic_circle_check
    ProjectStatus.CANCELLED -> R.drawable.ic_circle_x
}

@Composable
internal fun ProjectViewMenu(nav: ProjectNavigation) {
    var open by remember { mutableStateOf(false) }
    Box {
        IconButton(if (nav.timeline) R.drawable.ic_list_tree else R.drawable.ic_layout_grid, "Project view") { open = true }
        if (open) Menu({ open = false }, width = 198.dp) {
            MenuItem("Cards", R.drawable.ic_layout_grid, !nav.timeline) { nav.showTimeline(false); open = false }
            MenuItem("Timeline", R.drawable.ic_list_tree, nav.timeline) { nav.showTimeline(true); open = false }
        }
    }
}

@Composable
internal fun Projects(app: AppState, state: LibraryState, today: LocalDate) {
    var draft by rememberSaveable { mutableStateOf<String?>(null) }
    val colors = LocalStashColors.current
    Box(Modifier.fillMaxSize().tabReveal(app.projects.timeline)) {
        if (state.projects.isEmpty()) {
            Column(Modifier.fillMaxWidth().padding(top = 52.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                BasicText("No projects yet", style = StashType.section.copy(color = colors.ink))
                Pill("New project", true, icon = R.drawable.ic_plus) { draft = newId() }
            }
        } else {
            if (app.projects.timeline) Timeline(app, state, today) else {
                val summaries = remember(state.tasks, state.projects, today) { state.summaries(today) }
                LazyVerticalGrid(GridCells.Adaptive(270.dp), state = rememberTabGrid(), contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset,
                    top = 8.dp, bottom = 108.dp), horizontalArrangement = Arrangement.spacedBy(18.dp),
                    verticalArrangement = Arrangement.spacedBy(22.dp)) {
                    items(summaries, key = { it.project.id }) { row ->
                        ProjectTarget(app, state, row.project) {
                            Column {
                                ProjectCover(state, row.project, full = false)
                                Spacer(Modifier.height(11.dp))
                                Progress(state, row)
                                Row(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.SpaceBetween) {
                                    val style = StashType.projectProgress.copy(color = colors.secondary)
                                    BasicText("${row.done} of ${row.total} done", Modifier.weight(1f), style)
                                    val project = row.project
                                    val end = project.end?.takeIf { project.status == ProjectStatus.ACTIVE }
                                    BasicText(end?.let { "Ends ${it.projectDate(today)}" } ?: project.status.label, Modifier.weight(1f, false), style)
                                }
                            }
                        }
                    }
                }
            }
            AddButton("New project", Modifier.align(Alignment.BottomEnd)) { draft = newId() }
        }
    }
    // Opening the project removes this page in the same frame as saving the form.
    // A new draft must never restore the fields saved with the previous page.
    draft?.let { id -> key(id) { ProjectForm(app, state, null) { draft = null } } }
}

@Composable
internal fun ProjectTarget(app: AppState, state: LibraryState, project: Project, content: @Composable () -> Unit) {
    val menu = rememberHoldMenu()
    Box(menu.track.fillMaxWidth().combinedClickable(role = Role.Button, onLongClickLabel = "Project actions",
        onLongClick = menu::show, onClick = { app.projectId = project.id })) {
        content()
        if (menu.visible) ProjectActions(app, state, project, at = menu.at, close = menu::close)
    }
}

@Composable
internal fun ProjectCover(state: LibraryState, project: Project, full: Boolean) {
    val notebook = state.notebook(project.notebookId)
    val tint = notebook?.tint ?: project.tint
    val ink = tint.shades.ink
    val inset = if (full) 20.dp else 16.dp
    Box(Modifier.fillMaxWidth().heightIn(min = 124.dp).clip(if (full) RoundedCornerShape(20.dp) else StashShape.card).cover(tint, project.id + "x")) {
        Column(Modifier.padding(start = inset, end = inset, top = inset, bottom = if (full) 58.dp else 48.dp)) {
            BasicText(project.name, Modifier.semantics { heading() }, StashType.title.copy(color = ink,
                fontSize = if (full) 30.sp else 23.sp, lineHeight = if (full) 32.sp else 25.sp,
                letterSpacing = if (full) (-.03).em else (-.025).em),
                maxLines = if (full) Int.MAX_VALUE else 3, overflow = TextOverflow.Ellipsis)
            if (full && project.details.isNotBlank()) BasicText(project.details, Modifier.padding(top = 7.dp), StashType.body.copy(color = ink))
        }
        if (!full) Badge(notebook, Modifier.align(Alignment.BottomStart).padding(start = inset, bottom = 12.dp), onCover = true)
    }
}

@Composable
private fun Progress(state: LibraryState, row: ProjectSummary) {
    val tint = state.notebook(row.project.notebookId)?.tint ?: row.project.tint
    Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(4.dp)).background(LocalStashColors.current.pressed)) {
        Spacer(Modifier.fillMaxWidth(row.ratio?.toFloat() ?: 0f).fillMaxHeight().background(tint.shades.middle))
    }
}

@Composable
internal fun ProjectActions(app: AppState, state: LibraryState, project: Project, statusOnly: Boolean = false,
    at: IntOffset? = null, close: () -> Unit) {
    var status by remember { mutableStateOf(statusOnly) }
    var edit by rememberSaveable { mutableStateOf(false) }
    if (edit) {
        ProjectForm(app, state, project, close)
        return
    }
    Menu(close, at = at) {
        if (status) {
            for (value in ProjectStatus.entries) MenuItem(value.label, value.icon(), value == project.status) {
                app.library.updateProject(project.id) { it.copy(status = value) }
                close()
            }
        } else {
            MenuItem("Status", project.status.icon(), detail = project.status.label) { status = true }
            MenuItem("Edit project", R.drawable.ic_pencil) { edit = true }
            MenuSeparator()
            MenuItem("Delete project", R.drawable.ic_trash, isDanger = true) { close(); app.deleteProject(project.id) }
        }
    }
}

@Composable
internal fun ProjectSummaryHeader(app: AppState, state: LibraryState, project: Project, tasks: List<TaskItem>, today: LocalDate) {
    val colors = LocalStashColors.current
    val row = ProjectSummary.of(project, tasks.count { it.isDone }, tasks.count { !it.isCancelled }, today)
    var status by remember { mutableStateOf(false) }
    ProjectCover(state, project, true)
    FlowRow(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
        itemVerticalAlignment = Alignment.CenterVertically) {
        Box {
            Box(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button) { status = true }, Alignment.Center) {
                ToneBadge(project.status.label, project.status.tint, icon = project.status.icon(), large = true)
            }
            if (status) ProjectActions(app, state, project, statusOnly = true) { status = false }
        }
        row.health?.let { ToneBadge(it.label, it.tint, large = true) }
        val from = project.start?.projectDate(today)
        val to = project.end?.projectDate(today)
        val dates = when {
            from != null && to != null -> "$from to $to"
            from != null -> "Starts $from"
            to != null -> "Ends $to"
            else -> null
        }
        if (dates != null) BasicText(dates, Modifier.padding(vertical = 5.dp),
            StashType.projectProgress.copy(color = colors.secondary))
    }
    Progress(state, row)
    BasicText("${row.done} of ${row.total} done", Modifier.padding(top = 7.dp, bottom = 10.dp),
        StashType.projectProgress.copy(color = colors.secondary))
}
