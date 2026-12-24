package local.stash.app

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import local.stash.document.*
import local.stash.model.LibraryState
import local.stash.model.TaskItem

internal fun List<TaskItem>.suggestions(text: String): List<TaskItem> {
    val q = text.trim()
    return filter { it.title.contains(q, ignoreCase = true) }
        .sortedWith(compareBy<TaskItem> { !it.isOpen }.thenByDescending { it.title.startsWith(q, true) }.thenByDescending { it.created })
        .take(8)
}

private enum class Sheet { TASK, PICTURE, NOTE }
private data class Command(
    val name: String, val icon: Int, val keywords: String = "", val sheet: Sheet? = null,
    val run: Transaction.() -> Boolean = { true },
)

private fun commands(table: Boolean) = buildList {
    add(Command("Heading", R.drawable.ic_heading_2, "h2 heading 2") { toggleHeading(2) })
    add(Command("Smaller heading", R.drawable.ic_heading_3, "h3 heading 3") { toggleHeading(3) })
    add(Command("Text", R.drawable.ic_pilcrow, "paragraph normal") { isActive("paragraph") || setBlock("paragraph") })
    for (item in formats.drop(1)) add(Command(item.label, item.icon, when (item.label) {
        "Numbers" -> "ordered list"
        "Bullets" -> "unordered list"
        "Checklist" -> "checklist todo"
        else -> ""
    }, run = item.toggle))
    if (!table) {
        add(Command("Table", R.drawable.ic_table, "grid") { insertTable(3, 2, true) })
        add(Command("Collapsible section", R.drawable.ic_chevrons_down_up, "details toggle") { insertSection() })
    }
    add(Command("Task", R.drawable.ic_circle_check, "new task create todo", Sheet.TASK))
    add(Command("Mention a task", R.drawable.ic_tasks, "reference @") { insertText("@"); true })
    add(Command("Link to a note", R.drawable.ic_link, "reference [[", Sheet.NOTE))
    add(Command("Picture", R.drawable.ic_image, "image photo", Sheet.PICTURE))
    add(Command("Code", R.drawable.ic_code, "code block") { setBlock("codeBlock") })
    add(Command("Divider", R.drawable.ic_minus, "horizontal rule") { insertDivider() })
    add(Command("Date", R.drawable.ic_calendar, "today") { insertText(LocalDate.now().toString()); true })
    add(Command("Time", R.drawable.ic_clock, "now") { insertText(LocalTime.now().format(DateTimeFormatter.ofPattern("HH:mm"))); true })
    for (level in listOf(1, 4, 5, 6)) add(Command("Heading $level", R.drawable.ic_type, "h$level") { toggleHeading(level) })
}

@Composable
internal fun EditorSuggestions(app: AppState, state: LibraryState, open: OpenNote, page: NoteScroll, compact: Boolean,
    pickNote: (EditorQuery) -> Unit, picture: () -> Unit) {
    open.version
    val editor = open.editor
    val query = editor.state.editorQuery ?: return
    var dismissed by remember(query.from, query.task) { mutableStateOf(false) }
    if (dismissed) return
    val colors = LocalStashColors.current
    val q = query.text.trim()
    val table = editor.ask { isInTable }
    val items = remember(table, q, query.task) {
        if (query.task) emptyList() else commands(table).filter {
            it.name.contains(q, true) || it.keywords.contains(q, true)
        }.sortedByDescending { it.name.startsWith(q, true) }
    }
    if (!query.task && items.isEmpty()) return
    BackHandler { dismissed = true }
    fun createTask(title: String) {
        app.startTask(from = open)
        app.quickTask?.let { form ->
            form.query = query
            if (title.isNotEmpty()) form.type(TextFieldValue(title, TextRange(title.length)))
        }
    }
    val shape = StashShape.menu
    key(query.text) {
        Column(Modifier.padding(horizontal = 8.dp).fillMaxWidth().clip(shape).background(colors.raised)
            .border(1.dp, colors.line, shape).heightIn(max = if (compact) StashSize.control + StashSize.menuInset * 2 else 176.dp)
            .verticalScroll(rememberScrollState()).padding(StashSize.menuInset)) {
            if (query.task) {
                for (task in state.tasks.suggestions(q)) Option({ open.insertTask(task, query) }) {
                    TaskStageMark(task.stage, 18.dp)
                    BasicText(task.title, Modifier.weight(1f), StashType.menuLabel(false).copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    BasicText(state.taskDestination(task), Modifier.widthIn(max = 108.dp),
                        StashType.supporting.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Option({ createTask(q) }) {
                    Icon(R.drawable.ic_plus, StashSize.menuIcon)
                    BasicText(if (q.isEmpty()) "New task" else "Create “$q”", style = StashType.menuLabel(false).copy(color = colors.ink), maxLines = 1)
                }
            } else for (item in items) Option({
                if (item.sheet == Sheet.NOTE) pickNote(query)
                else if (item.sheet == Sheet.TASK) createTask("") else {
                    editor.closeUndoGroup()
                    if (editor.state.editorQuery != query) return@Option
                    page.note.perform {
                        clearQuery(query)
                        item.run(this)
                    }
                    editor.closeUndoGroup()
                    if (item.sheet == Sheet.PICTURE) picture()
                }
            }) {
                Icon(item.icon, StashSize.menuIcon)
                BasicText(item.name, style = StashType.menuLabel(false).copy(color = colors.ink))
            }
        }
    }
}
