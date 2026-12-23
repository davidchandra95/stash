package local.stash.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import local.stash.model.LibraryState
import local.stash.model.NoteFilter
import local.stash.model.NoteScope
import local.stash.model.NoteSort
import local.stash.model.NoteStatus
import local.stash.model.Notebook
import local.stash.model.Tint

@Composable
fun NotesPage(app: AppState, state: LibraryState) {
    var edited by remember { mutableStateOf<Notebook?>(null) }
    val notes = remember(state, app.place, app.filter, app.sort) { state.notes(app.place, app.filter, app.sort) }
    val here = (app.place as? NoteScope.InNotebook)?.let { state.notebook(it.id) }
    Column(Modifier.fillMaxSize()) {
        Bar(state.title(app.place)) {
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
            Box {
                var hasMenu by remember { mutableStateOf(false) }
                IconButton(R.drawable.ic_ellipsis, "View and notebook options") { hasMenu = true }
                if (hasMenu) ViewMenu(app, here, { edited = it }) { hasMenu = false }
            }
        }
        Box(Modifier.weight(1f)) {
            LazyVerticalGrid(
                if (app.hasCovers) GridCells.Adaptive(156.dp) else GridCells.Fixed(1), Modifier.fillMaxSize(),
                contentPadding = PaddingValues(start = 18.dp, end = 18.dp, bottom = 96.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(if (app.hasCovers) 18.dp else 0.dp),
            ) {
                item(key = "top", span = { GridItemSpan(maxLineSpan) }) {
                    Column {
                        Notebooks(app, state) { edited = Notebook(name = "", tint = Tint.CORAL, parentId = null) }
                        Filters(app, state)
                    }
                }
                items(notes, { it.id }) { if (app.hasCovers) NoteCard(app, state, it) else NoteRow(app, state, it) }
                if (notes.isEmpty()) item(key = "empty", span = { GridItemSpan(maxLineSpan) }) { Empty(app) }
            }
            if (app.place != NoteScope.Trash) AddButton("New note", Modifier.align(Alignment.BottomEnd)) { app.newNote() }
        }
    }
    edited?.let { notebook -> NotebookForm(app, notebook) { edited = null } }
}

@Composable
private fun ViewMenu(app: AppState, notebook: Notebook?, onEdit: (Notebook) -> Unit, onDismiss: () -> Unit) = Menu(onDismiss) {
    MenuHeading("Show as")
    MenuItem("Covers", R.drawable.ic_layout_grid, isChosen = app.hasCovers) { app.hasCovers = true; onDismiss() }
    MenuItem("List", R.drawable.ic_list, isChosen = !app.hasCovers) { app.hasCovers = false; onDismiss() }
    MenuHeading("Sort by")
    for (sort in NoteSort.entries) {
        val icon = when (sort) {
            NoteSort.EDITED -> R.drawable.ic_clock
            NoteSort.TITLE -> R.drawable.ic_type
            NoteSort.PINNED -> R.drawable.ic_pin
        }
        MenuItem(sort.label, icon, isChosen = app.sort == sort) { app.sort = sort; onDismiss() }
    }
    if (notebook != null) {
        MenuHeading("Notebook")
        MenuItem("Edit notebook", R.drawable.ic_pencil) { onDismiss(); onEdit(notebook) }
        MenuItem("New notebook inside", R.drawable.ic_plus) { onDismiss(); onEdit(Notebook(name = "", tint = notebook.tint, parentId = notebook.id)) }
    }
}

@Composable
private fun Notebooks(app: AppState, state: LibraryState, onNew: () -> Unit) {
    val colors = LocalStashColors.current
    val place = (app.place as? NoteScope.InNotebook)?.id
    val root = place?.let(state::root)
    Row(Modifier.horizontalScroll(rememberScrollState())) {
        Tile("All", app.place == NoteScope.All, { Square(R.drawable.ic_notebook_pen) }) { app.place = NoteScope.All }
        Tile("Quick", app.place == NoteScope.QuickAccess, { Square(R.drawable.ic_bookmark) }) { app.place = NoteScope.QuickAccess }
        for (notebook in state.children(null)) {
            Tile(notebook.name, notebook.id == root, { Thumb(notebook.tint, notebook.id, 52.dp) }) { app.place = NoteScope.InNotebook(notebook.id) }
        }
        Tile("New", false, {
            Box(Modifier.size(52.dp).border(2.dp, colors.pressed, RoundedCornerShape(14.dp)), Alignment.Center) { Icon(R.drawable.ic_plus) }
        }, onNew)
        Tile("Trash", app.place == NoteScope.Trash, { Square(R.drawable.ic_trash) }) { app.place = NoteScope.Trash }
    }
    Line()
    if (root == null) return
    val inside = state.notebooksInOrder.filter { it.notebook.id != root && state.root(it.notebook.id) == root }
    if (inside.isEmpty()) return
    Row(Modifier.padding(top = 8.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp)) {
        for (notebook in listOfNotNull(state.notebook(root)) + inside.map { it.notebook }) {
            val label = if (notebook.id == root) "All of ${notebook.name}" else notebook.name
            Pill(label, place == notebook.id, thumb = { Thumb(notebook.tint, notebook.id, 25.dp) }) { app.place = NoteScope.InNotebook(notebook.id) }
        }
    }
}
@Composable
private fun Square(@DrawableRes icon: Int) =
    Box(Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)).background(LocalStashColors.current.pressed), Alignment.Center) { Icon(icon) }

@Composable
private fun Tile(label: String, isChosen: Boolean, picture: @Composable () -> Unit, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    Column(
        Modifier.width(74.dp).clickable(role = Role.Tab, onClick = onClick).semantics { selected = isChosen }.padding(top = 6.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        picture()
        BasicText(
            label, Modifier.padding(start = 4.dp, end = 4.dp, top = 7.dp, bottom = 9.dp), StashType.label.copy(color = if (isChosen) colors.ink else colors.secondary),
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
        Spacer(Modifier.size(50.dp, 3.dp).clip(RoundedCornerShape(topStart = 3.dp, topEnd = 3.dp)).background(if (isChosen) colors.ink else Color.Transparent))
    }
}

@Composable
private fun Filters(app: AppState, state: LibraryState) {
    val filter = app.filter
    Row(Modifier.padding(top = 8.dp, bottom = 6.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp)) {
        Pill("Pinned", filter.isPinned, icon = R.drawable.ic_pin) { app.filter = filter.copy(isPinned = !filter.isPinned) }
        Pill("Open to-dos", filter.hasOpenTasks, icon = R.drawable.ic_list_checks) { app.filter = filter.copy(hasOpenTasks = !filter.hasOpenTasks) }
        Box {
            var hasMenu by remember { mutableStateOf(false) }
            Pill(filter.status?.label ?: "Status", filter.status != null, icon = filter.status?.icon() ?: R.drawable.ic_circle) { hasMenu = true }
            if (hasMenu) Menu({ hasMenu = false }) {
                for (status in listOf(null) + NoteStatus.entries) {
                    MenuItem(status?.label ?: "Any status", status?.icon() ?: R.drawable.ic_circle, isChosen = filter.status == status) {
                        app.filter = filter.copy(status = status)
                        hasMenu = false
                    }
                }
            }
        }
        val tags = remember(state) { state.noteTags }
        if (tags.isNotEmpty() || filter.tag != null) Box {
            var hasMenu by remember { mutableStateOf(false) }
            Pill(filter.tag ?: "Tags", filter.tag != null, icon = R.drawable.ic_hash) { hasMenu = true }
            if (hasMenu) Menu({ hasMenu = false }) {
                for (tag in listOf(null) + tags) MenuItem(tag ?: "Any tag", R.drawable.ic_hash, isChosen = filter.tag == tag) {
                    app.filter = filter.copy(tag = tag)
                    hasMenu = false
                }
            }
        }
    }
}

@Composable
private fun Empty(app: AppState) {
    val colors = LocalStashColors.current
    val isTrash = app.place == NoteScope.Trash
    Column(Modifier.fillMaxWidth().padding(vertical = 56.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        BasicText(if (isTrash) "Trash is empty" else "No notes here", style = StashType.section.copy(color = colors.ink))
        val hint = if (app.filter.isActive) "Clear the filters to see more." else if (isTrash) "Deleted notes wait here." else "Write the first one."
        BasicText(hint, style = StashType.body.copy(color = colors.secondary))
        if (app.filter.isActive) NoticeButton("Clear filters") { app.filter = NoteFilter() }
        else if (!isTrash) NoticeButton("New note") { app.newNote() }
    }
}

/** Names and colors a notebook, a new one too. */
@Composable
private fun NotebookForm(app: AppState, notebook: Notebook, onClose: () -> Unit) {
    val colors = LocalStashColors.current
    val isNew = app.library.state.notebook(notebook.id) == null
    var name by remember { mutableStateOf(notebook.name) }
    var tint by remember { mutableStateOf(notebook.tint) }
    fun save() {
        val changed = notebook.copy(name = name.trim(), tint = tint)
        if (changed.name.isEmpty()) return
        if (isNew) app.library.add(changed) else app.library.updateNotebook(notebook.id) { it.copy(name = changed.name, tint = tint) }
        if (isNew) app.place = NoteScope.InNotebook(changed.id)
        onClose()
    }
    Dialog(onClose) {
        Column(
            Modifier.widthIn(max = 420.dp).fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(colors.raised).padding(20.dp), Arrangement.spacedBy(16.dp),
        ) {
            BasicText(if (isNew) "New notebook" else "Edit notebook", Modifier.semantics { heading() }, StashType.section.copy(color = colors.ink))
            Field(
                name, "Name", Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(colors.fill).padding(horizontal = 15.dp), onDone = ::save,
            ) { name = it }
            FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                for (choice in Tint.entries) Box(
                    Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.RadioButton) { tint = choice }
                        .semantics { contentDescription = choice.name.lowercase(); selected = choice == tint },
                    Alignment.Center,
                ) {
                    if (choice == tint) Box(Modifier.size(46.dp).border(2.5.dp, colors.ink, CircleShape))
                    Box(Modifier.size(36.dp).clip(CircleShape).background(choice.shades.middle))
                }
            }
            Row(Modifier.align(Alignment.End), Arrangement.spacedBy(8.dp)) {
                NoticeButton("Cancel", onClick = onClose)
                NoticeButton(if (isNew) "Create" else "Save", enabled = name.isNotBlank(), onClick = ::save)
            }
        }
    }
}
