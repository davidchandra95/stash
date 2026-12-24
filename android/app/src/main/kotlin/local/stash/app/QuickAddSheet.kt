package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.stash.model.*

@Composable
internal fun QuickAddSheet(app: AppState, state: LibraryState, form: QuickTask) {
    val colors = LocalStashColors.current
    val close = { app.quickTask = null }
    val draft = form.draft
    var error by remember(draft) { mutableStateOf<String?>(null) }
    var picker by rememberSaveable { mutableStateOf<Picker?>(null) }
    var editingDetails by rememberSaveable { mutableStateOf(false) }
    fun submit() {
        if (draft.isEmpty || form !== app.quickTask) return
        draft.inputProblem?.let { error = it; return }
        when {
            form.from != null && app.note !== form.from -> error = "The note has changed. Close this form and try again."
            draft.projectId != null && state.project(draft.projectId) == null ||
                draft.notebookId != null && state.taskDestinationNotebook(draft.notebookId) == null -> error = "Choose another destination."
            app.addTask(draft, form.from, form.reminders, form.query) -> close()
            else -> error = "A task link can’t go here. Choose another spot in the note."
        }
    }
    // Keep one window while choosing the date. Replacing it would flash the
    // uncovered page and tabs while the keyboard switches between the two.
    val back = if (picker == Picker.DATE) ({ picker = null }) else close
    SheetDialog(back) {
        if (picker == Picker.DATE) {
            WhenSheetContent(app, WhenPage.DATE, draft.schedule.withLengthIfMissing(app.taskLength), form.reminders,
                close = back, change = form::schedule, remind = { form.reminders = it })
            return@SheetDialog
        }
        val titleFocus = remember { FocusRequester() }
        val descriptionFocus = remember { FocusRequester() }
        val focus = if (editingDetails) descriptionFocus else titleFocus
        LaunchedEffect(focus) { focus.requestFocus() }
        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing), Alignment.BottomCenter) {
            Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null, onClick = close).clearAndSetSemantics {})
            val short = maxHeight < 205.dp
            val choices = remember(state.tasks, state.notes, state.projects, state.notebooks, draft.text) { form.suggestions(state) }
            Column(
                Modifier.widthIn(max = 560.dp).fillMaxWidth().riseOnOpen().clip(RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp))
                    .background(colors.raised).semantics { paneTitle = "Add task" }
                    .verticalScroll(rememberScrollState()).padding(horizontal = 14.dp, vertical = if (short) 4.dp else 10.dp),
            ) {
                // A landscape keyboard can leave room for one input. Removing
                // the field being edited closes the keyboard again immediately.
                if (!short || !editingDetails) Row(verticalAlignment = Alignment.CenterVertically) {
                    val highlight = if (colors.isDark) Color(0xFF5C3020) else Color(0xFFFFE0CF)
                    BasicTextField(
                        value = form.field, onValueChange = form::type,
                        modifier = Modifier.weight(1f).heightIn(min = 46.dp).focusRequester(titleFocus)
                            .onFocusChanged { if (it.isFocused) editingDetails = false }.semantics { contentDescription = "Task" },
                        textStyle = StashType.body.copy(color = colors.ink, fontSize = 18.sp), singleLine = true,
                        cursorBrush = SolidColor(colors.accent),
                        keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { submit() }),
                        visualTransformation = VisualTransformation { text ->
                            val marked = buildAnnotatedString {
                                append(text)
                                for (word in draft.words) if (word.span.to <= length) {
                                    addStyle(SpanStyle(background = highlight), word.span.from, word.span.to)
                                }
                            }
                            TransformedText(marked, OffsetMapping.Identity)
                        },
                        decorationBox = { input ->
                            Box(contentAlignment = Alignment.CenterStart) {
                                if (draft.text.isEmpty()) BasicText(if (form.smart) "Submit travel form by next Wed p1" else "Task",
                                    style = StashType.body.copy(color = colors.secondary, fontSize = 18.sp), maxLines = 1, overflow = TextOverflow.Ellipsis)
                                input()
                            }
                        },
                    )
                    IconButton(R.drawable.ic_x, "Close", onClick = close)
                }
                if (!short || editingDetails) Row(verticalAlignment = Alignment.CenterVertically) {
                    BasicTextField(
                        form.description, form::details, Modifier.weight(1f).heightIn(min = 38.dp).focusRequester(descriptionFocus)
                            .onFocusChanged { if (it.isFocused) editingDetails = true }.semantics { contentDescription = "Description" },
                        textStyle = StashType.body.copy(color = colors.ink, fontSize = 15.sp), cursorBrush = SolidColor(colors.accent),
                        maxLines = 3, keyboardOptions = KeyboardOptions(KeyboardCapitalization.Sentences, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { submit() }),
                        decorationBox = { input ->
                            Box(contentAlignment = Alignment.CenterStart) {
                                if (draft.details.isEmpty()) BasicText("Description", style = StashType.body.copy(color = colors.secondary, fontSize = 15.sp))
                                input()
                            }
                        },
                    )
                    if (short) IconButton(R.drawable.ic_x, "Close", onClick = close)
                }
                error?.let { BasicText(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, StashType.small.copy(color = colors.danger)) }
                @Composable fun suggestions() {
                    for (option in choices) {
                        val book = state.notebook(option.notebookId)
                        Pill(option.label, thumb = book?.let { { Thumb(it.tint, it.id, 20.dp) } }) {
                            form.choose(option)
                            focus.requestFocus()
                        }
                    }
                }
                if (choices.isNotEmpty() && !short) Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(6.dp)) {
                    suggestions()
                }
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    key(if (short) picker else null, short && choices.isNotEmpty()) {
                        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()).focusProperties { canFocus = false },
                            Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                            if (short && picker == null) suggestions()
                            QuickOptions(form, state, short, picker, { picker = it }, onTag = {
                                form.tagShortcut()
                                if (editingDetails) editingDetails = false else titleFocus.requestFocus()
                            }) { focus.requestFocus() }
                        }
                    }
                    Box(Modifier.size(48.dp).clip(RoundedCornerShape(15.dp)).background(if (draft.isEmpty) colors.pressed else colors.ink)
                        .clickable(enabled = !draft.isEmpty, role = Role.Button) { submit() }.semantics { contentDescription = "Add task" },
                        Alignment.Center) { Icon(R.drawable.ic_arrow_up, 24.dp, colors.background) }
                }
            }
            // Keeping the keyboard open makes the popup non-focusable. Catch the
            // outside tap here so it cannot also close or submit the draft.
            if (!short && picker != null) {
                Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) { picker = null }
                    .clearAndSetSemantics {})
            }
        }
    }
}

private enum class Picker { DATE, DESTINATION, PRIORITY }

@Composable
private fun QuickOptions(
    form: QuickTask, state: LibraryState, short: Boolean, picker: Picker?, show: (Picker?) -> Unit,
    onTag: () -> Unit, focus: () -> Unit,
) {
    val draft = form.draft
    val colors = LocalStashColors.current
    val schedule = draft.schedule
    // With a landscape keyboard, use the toolbar itself for choices.
    val inline = short && picker != null
    if (inline) {
        androidx.activity.compose.BackHandler { show(null) }
        IconButton(R.drawable.ic_arrow_left, "Back") { show(null) }
    }
    @Composable fun options(kind: Picker, button: @Composable () -> Unit, content: @Composable () -> Unit) {
        if (inline) {
            if (picker == kind) content()
        } else Box {
            button()
            if (picker == kind) Menu({ show(null) }, keepKeyboard = true) { content() }
        }
    }
    @Composable fun item(
        label: String, icon: Int? = null, selected: Boolean = false, detail: String? = null,
        thumb: (@Composable () -> Unit)? = null, onClick: () -> Unit,
    ) {
        if (inline) Pill(label, selected, icon = icon, thumb = thumb, onClick = onClick)
        else MenuItem(label, icon, selected, detail = detail, thumb = thumb, onClick = onClick)
    }
    if (!inline) Chip(if (schedule.repeats == null) R.drawable.ic_calendar else R.drawable.ic_repeat,
        draft.whenLabel ?: "Date", active = schedule.day != null) { show(Picker.DATE) }
    val project = state.project(draft.projectId)
    val book = state.notebook(draft.notebookId)
    options(Picker.DESTINATION, {
        Chip(R.drawable.ic_inbox, project?.name ?: book?.name ?: "Inbox", active = project != null || book != null,
            project = project, notebook = book) { show(Picker.DESTINATION) }
    }) {
        TaskDestinations(state, draft.projectId, draft.notebookId, inline) { projectId, notebookId ->
            show(null)
            form.destination(projectId, notebookId)
            focus()
        }
    }
    options(Picker.PRIORITY, {
        val active = draft.priority != Priority.NONE
        Chip(R.drawable.ic_flag, if (active) draft.priority.word.uppercase() else "", "Priority", active,
            if (active) draft.priority.color(colors) else colors.ink) { show(Picker.PRIORITY) }
    }) {
        for (level in Priority.entries.reversed()) item(level.label, selected = draft.priority == level,
            thumb = { Icon(R.drawable.ic_flag, 20.dp, level.color(colors)) }) {
            show(null)
            form.priority(level)
            focus()
        }
    }
    if (form.smart && !inline) Chip(R.drawable.ic_hash, "", "Tag", onClick = onTag)
}

@Composable
private fun Chip(icon: Int, label: String, description: String = label, active: Boolean = false,
    tint: Color = LocalStashColors.current.ink, project: Project? = null, notebook: Notebook? = null, onClick: () -> Unit) {
    val colors = LocalStashColors.current
    val shape = RoundedCornerShape(13.dp)
    Box(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = onClick)
        .semantics { if (label.isEmpty()) contentDescription = description }, Alignment.Center) {
        Row(Modifier.heightIn(min = 42.dp).widthIn(min = 46.dp).background(colors.fill, shape)
            .then(if (active) Modifier.border(1.5.dp, colors.line, shape) else Modifier).padding(horizontal = 12.dp),
            Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            when {
                project != null -> Thumb(project.tint, project.id, 20.dp)
                notebook != null -> Thumb(notebook.tint, notebook.id, 20.dp)
                else -> Icon(icon, 19.dp, tint)
            }
            if (label.isNotEmpty()) BasicText(label, Modifier.widthIn(max = 170.dp), StashType.button.copy(color = colors.ink, fontSize = 14.sp),
                maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
