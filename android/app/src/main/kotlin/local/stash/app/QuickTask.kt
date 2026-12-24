package local.stash.app

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import java.time.Instant
import java.time.LocalDate
import local.stash.document.Span
import local.stash.model.LibraryState
import local.stash.model.Priority
import local.stash.model.Schedule
import local.stash.model.TaskDraft
import local.stash.model.TaskItem

private val suffix = Regex("""(?:^|\s)([#@])([\p{L}\p{N}_-]*)$""")
private val qualifiedDay = Regex("""\b(on|by|due|next|this) $""", RegexOption.IGNORE_CASE)

/** Home has no highlights to dismiss. Leave bare "sun" and "sat" alone there. */
internal fun homeTask(text: String, today: LocalDate, smart: Boolean = true, priority: Priority = Priority.NONE): TaskDraft {
    var draft = TaskDraft.new(today, priority = priority, smart = smart).withText(text)
    while (true) {
        val day = draft.words.firstOrNull { it.kind == TaskDraft.Kind.DATE } ?: return draft
        if (day.text.lowercase() !in listOf("sun", "sat") || qualifiedDay.containsMatchIn(text.take(day.span.from))) return draft
        draft = draft.dismiss(day)
    }
}

internal val TaskDraft.suggestFirst: Boolean get() = schedule.day != null && title != text.trim()
internal val TaskDraft.inputProblem: String? get() = when {
    title.length > 500 && title.codePointCount(0, title.length) > 500 -> "Use up to 500 characters for the task title."
    details.length > 10000 && details.codePointCount(0, details.length) > 10000 -> "Use up to 10,000 characters in the description."
    tags.size > 20 -> "Use up to 20 different tags."
    else -> null
}
internal fun TaskDraft.toNewTask(now: Instant): TaskItem =
    task(now).let { task -> task.copy(title = task.title.replaceFirstChar { it.uppercase() }) }

/** The draft survives rotation with the app. No view or keyboard is kept here. */
internal class QuickTask(
    val today: LocalDate, due: LocalDate? = null, val from: OpenNote? = null,
    val smart: Boolean = true, priority: Priority = Priority.NONE,
) {
    var query: local.stash.document.EditorQuery? = null
    var reminders by mutableStateOf<List<Int>?>(null)
    var draft by mutableStateOf(TaskDraft.new(today, due, priority, smart = smart))
        private set
    var field by mutableStateOf(TextFieldValue())
        private set
    var description by mutableStateOf(TextFieldValue())
        private set

    fun type(next: TextFieldValue) {
        val old = field
        if (next.text.length > 500) return
        // Some keyboards send a replacement instead of a Backspace/Delete key event.
        if (old.selection.collapsed && old.text.length == next.text.length + 1 && next.selection.collapsed) {
            val cursor = old.selection.start
            val back = next.selection.start == cursor - 1
            val at = if (back) cursor - 1 else cursor
            if (at in old.text.indices && old.text.removeRange(at, at + 1) == next.text) {
                val word = draft.words.firstOrNull { if (back) it.span.to == cursor else it.span.from == cursor }
                if (word != null) {
                    draft = draft.dismiss(word)
                    field = old.copy(composition = null)
                    return
                }
            }
        }
        draft = draft.withText(next.text)
        field = next.copy(text = draft.text)
    }

    private fun replace(next: TaskDraft, cursor: Int = next.text.length) {
        if (next.text.length > 500) return
        draft = next
        field = TextFieldValue(next.text, TextRange(cursor))
    }
    fun details(next: TextFieldValue) {
        if (next.text != draft.details) draft = draft.withDetails(next.text)
        description = next
    }
    fun priority(level: Priority) = replace(draft.withPriority(level))
    fun schedule(value: Schedule) = replace(draft.withSchedule(value))
    fun destination(projectId: String?, notebookId: String?) {
        draft = if (projectId != null) draft.withProject(projectId) else draft.withNotebook(notebookId)
    }

    fun tagShortcut() {
        val text = draft.text.trimEnd()
        replace(draft.withText(if (text.isEmpty()) "#" else "$text #"))
    }

    data class Suggestion(val label: String, val projectId: String? = null, val notebookId: String? = null)
    fun suggestions(state: LibraryState): List<Suggestion> {
        val match = suffix.find(draft.text) ?: return emptyList()
        if (!smart && match.groupValues[1] == "#") return emptyList()
        val query = match.groupValues[2]
        return if (match.groupValues[1] == "@") {
            val projects = state.projects.filter { it.name.contains(query, ignoreCase = true) }.map { Suggestion(it.name, it.id) }
            val notebooks = state.taskNotebooks.mapNotNull { (book) ->
                val parent = state.notebook(book.parentId)
                val label = if (parent == null) book.name else "${parent.name} / ${book.name}"
                if (label.contains(query, ignoreCase = true)) Suggestion(label, notebookId = book.id) else null
            }
            projects + notebooks
        } else {
            state.taskTags.filter { it.startsWith(query, ignoreCase = true) && it != query }.map { Suggestion("#$it") }
        }
    }
    fun choose(option: Suggestion) {
        val match = suffix.find(draft.text) ?: return
        val span = Span(match.groups[1]!!.range.first, draft.text.length)
        val tag = option.projectId == null && option.notebookId == null
        val edit = draft.replace(span, if (tag) option.label + " " else "")
        replace(edit.draft, edit.cursor)
        if (!tag) destination(option.projectId, option.notebookId)
    }
}
