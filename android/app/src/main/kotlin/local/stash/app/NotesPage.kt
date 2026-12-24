package local.stash.app

import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import local.stash.model.LibraryState
import local.stash.model.NoteFilter
import local.stash.model.NoteScope
import local.stash.model.NoteSort
import local.stash.model.NoteStatus
import local.stash.model.Notebook
import local.stash.model.Tint

@Composable
fun NotesPage(app: AppState, state: LibraryState) {
    val drag = remember { NoteDrag() }
    val books = rememberScrollState()
    val children = rememberScrollState()
    var edited by rememberSaveable(stateSaver = notebookSaver) { mutableStateOf<Notebook?>(null) }
    val notes = remember(state, app.place, app.filter, app.sort, app.deleting) {
        val list = state.notes(app.place, app.filter, app.sort)
        if (app.place == NoteScope.Trash && app.deleting.isNotEmpty()) list.filterNot { it.id in app.deleting } else list
    }
    val here = (app.place as? NoteScope.InNotebook)?.takeUnless { app.pdfList }?.let { state.notebook(it.id) }
    Column(Modifier.fillMaxSize()) {
        Bar(if (app.pdfList) "PDFs" else state.title(app.place)) {
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
            Box {
                var hasMenu by remember { mutableStateOf(false) }
                IconButton(R.drawable.ic_ellipsis, "View and notebook options") { hasMenu = true }
                if (hasMenu) ViewMenu(app, here, { edited = it }) { hasMenu = false }
            }
        }
        if (app.pdfList) {
            PdfList(app) { Notebooks(app, state, books, children) { edited = it } }
        } else BoxWithConstraints(Modifier.weight(1f)) {
            val pageWidth = maxWidth
            val reveal = Modifier.tabReveal(app.place to app.hasCovers)
            val minCard = if (LocalDensity.current.fontScale > 1.35f) 220.dp else 156.dp
            LazyVerticalGrid(
                if (app.hasCovers) GridCells.Adaptive(minCard) else GridCells.Fixed(1), Modifier.fillMaxSize(),
                state = rememberTabGrid(), contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 96.dp), horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalArrangement = Arrangement.spacedBy(if (app.hasCovers) 18.dp else 0.dp),
            ) {
                item(key = "top", span = { GridItemSpan(maxLineSpan) }) {
                    // Let both horizontal strips scroll to the screen edges. The cards keep their gutters.
                    Column(Modifier.requiredWidth(pageWidth)) {
                        Notebooks(app, state, books, children) { edited = it }
                        Filters(app, state)
                    }
                }
                items(notes, { it.id }) { note ->
                    Box(reveal) {
                        if (app.hasCovers) NoteCard(app, state, note, drag) else NoteRow(app, state, note, drag)
                    }
                }
                if (notes.isEmpty()) item(key = "empty", span = { GridItemSpan(maxLineSpan) }) { Box(reveal) { Empty(app) } }
            }
            if (drag.moving != null) {
                Column(Modifier.fillMaxWidth().background(LocalStashColors.current.background)) {
                    Notebooks(app, state, books, children, drag) {}
                }
                MovingNote(drag)
            } else if (app.place != NoteScope.Trash) AddButton("New note", Modifier.align(Alignment.BottomEnd)) { app.newNote() }
        }
    }
    edited?.let { notebook -> NotebookForm(app, notebook) { edited = null } }
}

@Composable
private fun ViewMenu(app: AppState, notebook: Notebook?, onEdit: (Notebook) -> Unit, onDismiss: () -> Unit) = Menu(onDismiss, width = if (notebook == null) 202.dp else 252.dp) {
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
private fun Notebooks(app: AppState, state: LibraryState, books: ScrollState, children: ScrollState,
    drag: NoteDrag? = null, edit: (Notebook) -> Unit) {
    val colors = LocalStashColors.current
    val active = app.place.takeUnless { app.pdfList }
    val place = (active as? NoteScope.InNotebook)?.id
    val root = place?.let(state::root)
    fun select(scope: NoteScope) {
        app.pdfList = false
        app.place = scope
        app.filter = NoteFilter()
    }
    val tabs = remember { TabTrack() }
    val current = root?.let { NoteScope.InNotebook(it) } ?: active ?: "pdf"
    Row(Modifier.scrollOnDrag(drag, books).horizontalScroll(books).padding(start = 10.dp, end = 10.dp, top = 2.dp)
        .then(tabs.indicator(current, underlineInset = 10.dp)),
        Arrangement.spacedBy(2.dp)) {
        Tile("All", active == NoteScope.All, { Square(R.drawable.ic_notebook_pen) }, tabs.target(NoteScope.All)) { select(NoteScope.All) }
        for (notebook in state.children(null)) {
            androidx.compose.runtime.key(notebook.id) {
                val menu = rememberHoldMenu()
                val scope = NoteScope.InNotebook(notebook.id)
                Box {
                    Tile(notebook.name, notebook.id == root, { Thumb(notebook.tint, notebook.id, 52.dp) },
                        menu.track.notebookTarget(drag, notebook.id).then(tabs.target(scope)), onHold = menu::show) { select(scope) }
                    if (menu.visible) Menu(menu::close, at = menu.at) {
                        MenuItem("Rename or recolor", R.drawable.ic_pencil) { menu.close(); edit(notebook) }
                        MenuItem("New note here", R.drawable.ic_plus) { menu.close(); select(scope); app.newNote() }
                    }
                }
            }
        }
        Tile("Quick", active == NoteScope.QuickAccess, { Square(R.drawable.ic_bookmark) }, tabs.target(NoteScope.QuickAccess)) { select(NoteScope.QuickAccess) }
        Tile("New", false, {
            Box(Modifier.size(52.dp).drawBehind {
                val dash = 5.dp.toPx()
                drawRoundRect(colors.pressed, cornerRadius = CornerRadius(14.dp.toPx()),
                    style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(dash, dash))))
            }, Alignment.Center) { Icon(R.drawable.ic_plus) }
        }) { edit(Notebook(name = "", tint = Tint.PINK)) }
        Tile("PDFs", app.pdfList, { Square(R.drawable.ic_file_type) }, tabs.target("pdf")) { app.pdfList = true }
        Tile("Trash", active == NoteScope.Trash, { Square(R.drawable.ic_trash) }, tabs.target(NoteScope.Trash)) { select(NoteScope.Trash) }
    }
    Line()
    Spacer(Modifier.size(11.dp))
    if (root == null) return
    val inside = state.notebooksInOrder.filter { it.notebook.id != root && state.root(it.notebook.id) == root }
    if (inside.isEmpty()) return
    val childTabs = remember(root) { TabTrack() }
    Row(Modifier.padding(bottom = 2.dp).scrollOnDrag(drag, children).horizontalScroll(children).padding(horizontal = StashSize.pageInset)
        .then(childTabs.indicator(place, resting = colors.fill)), Arrangement.spacedBy(7.dp)) {
        for (notebook in listOfNotNull(state.notebook(root)) + inside.map { it.notebook }) {
            val label = if (notebook.id == root) "All of ${notebook.name}" else notebook.name
            Pill(label, place == notebook.id, Modifier.notebookTarget(drag, notebook.id, child = true),
                thumb = { Thumb(notebook.tint, notebook.id, StashSize.menuThumb) }, tab = childTabs.target(notebook.id)) {
                select(NoteScope.InNotebook(notebook.id))
            }
        }
    }
}
@Composable
private fun Square(@DrawableRes icon: Int) =
    Box(Modifier.size(52.dp).clip(RoundedCornerShape(14.dp)).background(LocalStashColors.current.pressed), Alignment.Center) { Icon(icon) }

@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun Tile(label: String, isChosen: Boolean, picture: @Composable () -> Unit, modifier: Modifier = Modifier,
    onHold: (() -> Unit)? = null, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    val target = remember { BringIntoViewRequester() }
    LaunchedEffect(isChosen) { if (isChosen) target.bringIntoView() }
    Column(
        modifier.widthIn(70.dp, 160.dp).bringIntoViewRequester(target)
            .combinedClickable(role = Role.Tab, onLongClick = onHold, onClick = onClick).semantics { selected = isChosen }
            .padding(start = 9.dp, end = 9.dp, top = 6.dp, bottom = 11.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        picture()
        BasicText(
            label, Modifier.padding(top = 7.dp), StashType.label.copy(color = if (isChosen) colors.ink else colors.secondary),
            maxLines = 1, overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun Filters(app: AppState, state: LibraryState) {
    val filter = app.filter
    val scroll = rememberScrollState()
    Row(Modifier.horizontalScroll(scroll).padding(horizontal = StashSize.pageInset).padding(bottom = if (app.hasCovers) 0.dp else 13.dp),
        Arrangement.spacedBy(7.dp)) {
        Pill("Pinned", filter.isPinned, icon = R.drawable.ic_pin) { app.filter = filter.copy(isPinned = !filter.isPinned) }
        Pill("Open to-dos", filter.hasOpenTasks, icon = R.drawable.ic_list_checks) { app.filter = filter.copy(hasOpenTasks = !filter.hasOpenTasks) }
        Box {
            var hasMenu by remember { mutableStateOf(false) }
            Pill(filter.status?.label ?: "Status", filter.status != null, icon = filter.status?.icon() ?: R.drawable.ic_circle) { hasMenu = true }
            if (hasMenu) Menu({ hasMenu = false }) {
                for (status in listOf(null) + NoteStatus.entries) {
                    MenuItem(status?.label ?: "Any status", status?.icon() ?: R.drawable.ic_circle, isChosen = filter.status == status) {
                        app.filter = filter.copy(status = status.takeUnless { it == filter.status })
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
                    app.filter = filter.copy(tag = tag.takeUnless { it == filter.tag })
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

private val notebookSaver = listSaver<Notebook?, String>(
    save = { book -> if (book == null) emptyList() else listOf(book.id, book.name, book.tint.name, book.parentId.orEmpty()) },
    restore = { Notebook(it[0], it[1], Tint.valueOf(it[2]), it[3].ifEmpty { null }) },
)

/** Names and colors a notebook, a new one too. */
@Composable
private fun NotebookForm(app: AppState, notebook: Notebook, onClose: () -> Unit) {
    val colors = LocalStashColors.current
    val isNew = app.library.state.notebook(notebook.id) == null
    var parent by rememberSaveable { mutableStateOf(notebook.parentId) }
    val name = rememberTextFieldState(notebook.name)
    var tint by rememberSaveable { mutableStateOf(notebook.tint) }
    fun save() {
        val changed = notebook.copy(name = name.text.toString().trim(), tint = tint, parentId = app.library.state.notebook(parent)?.id)
        if (changed.name.isEmpty()) return
        if (isNew) app.library.add(changed) else app.library.updateNotebook(notebook.id) { it.copy(name = changed.name, tint = tint) }
        if (isNew) {
            app.pdfList = false
            app.place = NoteScope.InNotebook(changed.id)
            app.filter = NoteFilter()
        }
        onClose()
    }
    TaskSheet(if (isNew) "New notebook" else "Edit notebook", onClose, form = true) {
        FormEntry("Name", "Recipes", name, focusOnOpen = true, onDone = ::save)
        FormLabel("Color")
        FlowRow {
            for (choice in Tint.entries) Box(
                Modifier.size(48.dp).clip(CircleShape).clickable(role = Role.RadioButton) { tint = choice }
                    .semantics { contentDescription = choice.name.lowercase(); selected = choice == tint },
                Alignment.Center,
            ) {
                if (choice == tint) Box(Modifier.size(46.dp).border(2.5.dp, colors.ink, CircleShape))
                Box(Modifier.size(36.dp).clip(CircleShape).background(choice.shades.middle))
            }
        }
        if (isNew) Pick("Inside", app.library.state.notebook(parent)?.name ?: "No notebook", empty = parent == null) { dismiss ->
            NotebookItems(app, parent) { parent = it; dismiss() }
        }
        FormButton(if (isNew) "Create notebook" else "Save", name.text.isNotBlank(), ::save)
    }
}
