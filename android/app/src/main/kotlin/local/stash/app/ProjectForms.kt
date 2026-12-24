package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.DateTimeFormatter
import java.util.Locale
import local.stash.model.*

internal val LocalDate.shortDate: String get() =
    format(DateTimeFormatter.ofPattern(if (year == LocalDate.now().year) "d MMM" else "d MMM yyyy", Locale.US))

@Composable
internal fun FormLabel(name: String) {
    BasicText(name, Modifier.padding(top = 12.dp, bottom = 5.dp), StashType.propertyLabel.copy(color = LocalStashColors.current.secondary))
}

@Composable
internal fun FormEntry(label: String, hint: String, field: TextFieldState, limit: Int? = null,
    focusOnOpen: Boolean = false, onDone: (() -> Unit)? = null) {
    FormLabel(label)
    val colors = LocalStashColors.current
    val focus = LocalFocusManager.current
    val requester = remember { FocusRequester() }
    if (focusOnOpen) LaunchedEffect(requester) { requester.requestFocus() }
    BasicTextField(
        field, Modifier.focusRequester(requester).fieldSurface(colors).heightIn(min = StashSize.control).semantics { contentDescription = label },
        lineLimits = TextFieldLineLimits.SingleLine, textStyle = StashType.body.copy(color = colors.ink),
        cursorBrush = SolidColor(colors.accent),
        inputTransformation = limit?.let { max -> InputTransformation {
            if (Character.codePointCount(asCharSequence(), 0, length) > max) revertAllChanges()
        } },
        keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
        onKeyboardAction = { if (onDone != null) onDone() else focus.clearFocus() },
        decorator = { input ->
            Box(contentAlignment = Alignment.CenterStart) {
                if (field.text.isEmpty()) BasicText(hint, style = StashType.body.copy(color = colors.secondary), maxLines = 1)
                input()
            }
        },
    )
}

@Composable
internal fun Pick(label: String, current: String, empty: Boolean = false, items: @Composable (close: () -> Unit) -> Unit) {
    val colors = LocalStashColors.current
    val focus = LocalFocusManager.current
    var expanded by remember { mutableStateOf(false) }
    FormLabel(label)
    Box {
        Row(Modifier.fillMaxWidth().clip(StashShape.control).background(colors.fill)
            .clickable(role = Role.Button) { focus.clearFocus(); expanded = true }
            .heightIn(min = StashSize.control).padding(horizontal = StashSize.fieldInset),
            verticalAlignment = Alignment.CenterVertically) {
            BasicText(current, Modifier.weight(1f), propertyStyle(empty), maxLines = 2, overflow = TextOverflow.Ellipsis)
            Icon(R.drawable.ic_chevron_down, StashSize.disclosure)
        }
        if (expanded) Menu({ expanded = false }) { items { expanded = false } }
    }
}

@Composable
internal fun FormButton(label: String, enabled: Boolean, save: () -> Unit) {
    val colors = LocalStashColors.current
    Box(Modifier.padding(top = 20.dp).fillMaxWidth().clip(StashShape.control)
        .background(if (enabled) colors.ink else colors.pressed).clickable(enabled, role = Role.Button, onClick = save)
        .heightIn(min = StashSize.primaryAction), Alignment.Center) {
        BasicText(label, style = StashType.button.copy(color = if (enabled) colors.background else colors.secondary))
    }
}

@Composable
internal fun ProjectForm(app: AppState, state: LibraryState, existing: Project?, close: () -> Unit) {
    val today = LocalDate.now()
    val nameField = rememberTextFieldState(existing?.name.orEmpty())
    val description = rememberTextFieldState(existing?.details.orEmpty())
    val name = nameField.text.toString()
    var book by rememberSaveable { mutableStateOf(if (existing == null) app.defaultNotebook else existing.notebookId) }
    var start by rememberSaveable { mutableStateOf(if (existing == null) today else existing.start) }
    var end by rememberSaveable { mutableStateOf(if (existing == null) today.plusDays(28) else existing.end) }
    var date by rememberSaveable { mutableStateOf<String?>(null) }
    var focusName by rememberSaveable { mutableStateOf(true) }
    fun chooseDate(field: String) {
        // Returning from the calendar should leave the keyboard out of the way.
        focusName = false
        date = field
    }
    val notebook = state.notebook(book)
    val valid = start == null || end == null || end!! >= start
    val choosing = date
    TaskSheet(choosing ?: if (existing == null) "New project" else "Edit project", close,
        back = if (choosing != null) ({ date = null }) else null, form = true) {
        if (choosing != null) {
            val selected = if (choosing == "Starts") start else end
            var month by rememberSaveable { mutableStateOf(YearMonth.from(selected ?: today)) }
            fun set(value: LocalDate?) {
                if (choosing == "Starts") start = value else end = value
                date = null
            }
            MonthGrid(month, selected, today, app.sundayFirst, { month = it }, ::set)
            MenuItem("Today", R.drawable.ic_calendar) { set(today) }
            MenuItem("No date", R.drawable.ic_x) { set(null) }
            return@TaskSheet
        }
        FormEntry("Name", "Paint the hallway", nameField, 200, focusOnOpen = focusName)
        FormEntry("Description", "Description", description, 10000)
        Pick("Notebook", notebook?.name ?: "No notebook", empty = notebook == null) { dismiss ->
            NotebookItems(app, book) { book = it; dismiss() }
        }
        if (existing != null) Pick("Starts", start?.shortDate ?: "No date", empty = start == null) { dismiss ->
            MenuItem("Choose date", R.drawable.ic_calendar) { dismiss(); chooseDate("Starts") }
            MenuItem("No date", R.drawable.ic_x, isChosen = start == null) { dismiss(); start = null }
        }
        val presets = listOf(7 to "In a week", 14 to "In 2 weeks", 28 to "In 4 weeks", 84 to "In 3 months")
        val preset = presets.firstOrNull { today.plusDays(it.first.toLong()) == end }
        Pick("Ends", preset?.second ?: end?.shortDate ?: "No date", empty = end == null) { dismiss ->
            for ((days, label) in presets) MenuItem(label, isChosen = days == preset?.first) {
                end = today.plusDays(days.toLong()); dismiss()
            }
            MenuItem("Choose date", R.drawable.ic_calendar) { dismiss(); chooseDate("Ends") }
            MenuItem("No date", R.drawable.ic_x, end == null) { end = null; dismiss() }
        }
        if (!valid) BasicText("Choose an end date on or after the start.", Modifier.padding(top = 10.dp),
            StashType.message.copy(color = LocalStashColors.current.danger))
        FormButton(if (existing == null) "Create project" else "Save project", valid && name.isNotBlank()) {
            val details = description.text.toString()
            val tint = notebook?.tint ?: existing?.tint ?: Tint.entries[state.projects.size % Tint.entries.size]
            fun values(p: Project) = p.copy(name = name.trim(), details = if (details == existing?.details) details else details.trim(),
                notebookId = notebook?.id, tint = if (existing != null && existing.notebookId == book) p.tint else tint,
                start = start, end = end)
            if (existing == null) {
                val project = values(Project(name = name.trim(), tint = tint))
                app.library.add(project)
                app.projectId = project.id
            } else app.library.updateProject(existing.id, ::values)
            close()
        }
    }
}

@Composable
internal fun FilterForm(state: LibraryState, filter: TaskFilter, close: () -> Unit, save: (TaskFilter) -> Unit) {
    val nameField = rememberTextFieldState(filter.name)
    val name = nameField.text.toString()
    var book by rememberSaveable { mutableStateOf(filter.notebookId) }
    var priorities by rememberSaveable { mutableStateOf(filter.priorities) }
    var dates by rememberSaveable { mutableStateOf(filter.dates) }
    var tags by rememberSaveable { mutableStateOf(filter.tags) }
    val levels = listOf("Any", "Low or higher", "Medium or higher", "High")
    fun levelsAt(index: Int) = if (index == 0) emptyList() else Priority.entries.drop(index)
    val level = levels.indices.find { levelsAt(it).toSet() == priorities.toSet() }
    TaskSheet(if (filter.name.isEmpty()) "New filter" else "Edit filter", close, form = true) {
        FormEntry("Name", "Work this week", nameField, TaskFilter.MAX_NAME, focusOnOpen = true)
        Pick("Notebook", if (book == null) "Any" else state.notebook(book)?.name ?: "Deleted notebook", empty = book == null) { dismiss ->
            MenuItem("Any", isChosen = book == null) { book = null; dismiss() }
            for ((notebook, depth) in state.notebooksInOrder) MenuItem(notebook.name, isChosen = notebook.id == book, indent = depth,
                thumb = { Thumb(notebook.tint, notebook.id, StashSize.menuThumb) }) { book = notebook.id; dismiss() }
        }
        Pick("Priority", level?.let { levels[it] } ?: priorities.joinToString { it.label }, empty = priorities.isEmpty()) { dismiss ->
            for ((index, label) in levels.withIndex()) MenuItem(label, isChosen = level == index) {
                priorities = levelsAt(index); dismiss()
            }
        }
        Pick("Due", dates.joinToString { it.label }.ifEmpty { "Any time" }, empty = dates.isEmpty()) { dismiss ->
            MenuItem("Any time", isChosen = dates.isEmpty()) { dates = emptyList(); dismiss() }
            for (option in TaskFilter.Date.entries) MenuItem(option.label, isChosen = option in dates) { dates = listOf(option); dismiss() }
        }
        Pick("Tag", tags.joinToString { "#$it" }.ifEmpty { "Any" }, empty = tags.isEmpty()) { dismiss ->
            MenuItem("Any", isChosen = tags.isEmpty()) { tags = emptyList(); dismiss() }
            for (tag in state.taskTags) MenuItem("#$tag", isChosen = tag in tags) { tags = listOf(tag); dismiss() }
        }
        FormButton("Save filter", name.isNotBlank()) {
            save(filter.copy(name = name.trim(), notebookId = book, priorities = priorities, dates = dates, tags = tags))
        }
    }
}
