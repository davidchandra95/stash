package local.stash.model

import java.time.Instant
import java.time.LocalDate
import local.stash.document.Span

/** A task while it is being typed, with the words that were understood in it. Every change gives a new draft. */
class TaskDraft private constructor(private val given: Given) {
    enum class Kind { DATE, TIME, TAG, PRIORITY }
    data class Word(val kind: Kind, val span: Span, val text: String)
    /** [cursor] is where typing goes on. */
    class Edit(val draft: TaskDraft, val cursor: Int)

    private data class Given(
        val today: LocalDate,
        val smart: Boolean = true,
        val text: String = "",
        val details: String = "",
        val projectId: String? = null,
        val notebookId: String? = null,
        /** Used when the text names no date or priority. */
        val defaultDue: LocalDate? = null,
        val defaultPriority: Priority = Priority.NONE,
        /** Set in a menu. Words typed later win over them. */
        val picked: Schedule = Schedule.of(),
        val pickedTags: List<String> = emptyList(),
        val pickedPriority: Priority? = null,
        /** Words that should stay plain text. */
        val dismissed: List<Dismissed> = emptyList(),
    )
    private data class Dismissed(val span: Span, val text: String)

    val text: String get() = given.text
    val details: String get() = given.details
    val projectId: String? get() = given.projectId
    val notebookId: String? get() = given.notebookId
    /** In the order they were typed. */
    val words: List<Word>
    val schedule: Schedule
    val priority: Priority
    val tags: List<String>

    init {
        val text = if (given.smart) given.text else ""
        val allTags = SmartInput.tags(text)
        fun SmartInput.Match<*>.isFree() = Dismissed(span, this.text) !in given.dismissed
        fun SmartInput.Match<*>.isOutsideTags() = allTags.none { it.span.from < span.to && span.from < it.span.to }
        fun SmartInput.Match<*>.word(kind: Kind) = Word(kind, span, this.text)

        val foundTags = allTags.filter { it.isFree() }
        val date = SmartInput.dates(text, given.today).lastOrNull { it.isFree() && it.isOutsideTags() }
        val clock = SmartInput.times(text).lastOrNull { it.isFree() && it.isOutsideTags() }
        val level = SmartInput.priorities(text).lastOrNull { it.isFree() }
        words = (
            foundTags.map { it.word(Kind.TAG) } +
                listOfNotNull(date?.word(Kind.DATE), clock?.word(Kind.TIME), level?.word(Kind.PRIORITY))
            ).sortedBy { it.span.from }

        val picked = given.picked
        val due = date?.value ?: picked.day ?: given.defaultDue ?: given.today.takeIf { clock != null }
        schedule = if (clock != null) {
            Schedule.of(due, clock.value.start, clock.value.end, picked.repeats)
        } else {
            Schedule.of(due, picked.time, picked.endTime, picked.repeats)
        }
        priority = level?.value ?: given.pickedPriority ?: given.defaultPriority
        tags = (given.pickedTags + foundTags.map { it.value }).distinct()
    }

    val title: String get() = SmartInput.title(text, words.map { it.span })
    val isEmpty: Boolean get() = text.isBlank()
    /** Null without a date. */
    val whenLabel: String? get() = schedule.label(given.today)

    fun withDetails(details: String): TaskDraft = TaskDraft(given.copy(details = details))
    fun withProject(projectId: String?): TaskDraft = TaskDraft(given.copy(projectId = projectId, notebookId = null))
    fun withNotebook(id: String?): TaskDraft = TaskDraft(given.copy(projectId = null, notebookId = id))
    fun withText(new: String): TaskDraft {
        val line = new.replace('\n', ' ')
        return if (line == text) this else TaskDraft(given.copy(text = line, dismissed = movedDismissed(line)))
    }
    /** Keeps a word as plain text. */
    fun dismiss(word: Word): TaskDraft = TaskDraft(given.copy(dismissed = given.dismissed + Dismissed(word.span, word.text)))

    fun withSchedule(schedule: Schedule): TaskDraft {
        // What was typed about it stays unless it says something else now.
        val changed = schedule.copyWithoutRepeat() != this.schedule.copyWithoutRepeat()
        val draft = if (changed) without(Kind.DATE, Kind.TIME) else this
        return TaskDraft(draft.given.copy(defaultDue = null, picked = schedule))
    }
    private fun Schedule.copyWithoutRepeat() = Schedule.of(day, time, endTime)

    fun withPriority(priority: Priority): TaskDraft =
        TaskDraft(without(Kind.PRIORITY).given.copy(defaultPriority = Priority.NONE, pickedPriority = priority))
    fun withTag(tag: String, isOn: Boolean): TaskDraft {
        val draft = removing { it.kind == Kind.TAG && SmartInput.tags(it.text).first().value == tag }
        val others = draft.given.pickedTags - tag
        return TaskDraft(draft.given.copy(pickedTags = if (isOn) others + tag else others))
    }
    /** Takes out what was typed to find something in a menu, or puts [word] in its place. */
    fun replace(span: Span, word: String = ""): Edit {
        val before = text.take(span.from)
        var after = text.drop(span.to)
        if (word.isEmpty() && (before.isEmpty() || before.last().isWhitespace())) after = after.trimStart()
        return Edit(withText(before + word + after), before.length + word.length)
    }

    fun task(created: Instant): TaskItem = applyTo(TaskItem(title = title, created = created))
    fun applyTo(task: TaskItem): TaskItem = task.copy(
        title = title, details = details.trim(), projectId = projectId, notebookId = notebookId, schedule = schedule, priority = priority, tags = tags,
    )

    private fun without(vararg kinds: Kind) = removing { it.kind in kinds }
    /** Removing one date can reveal another, which was not the last one before. */
    private fun removing(matches: (Word) -> Boolean): TaskDraft {
        var draft = this
        while (true) draft = draft.replace((draft.words.lastOrNull(matches) ?: return draft).span).draft
    }
    /** Dismissed words stay dismissed when the text around them changes. */
    private fun movedDismissed(new: String): List<Dismissed> {
        val start = text.commonPrefixWith(new).length
        var oldEnd = text.length
        var newEnd = new.length
        while (oldEnd > start && newEnd > start && text[oldEnd - 1] == new[newEnd - 1]) {
            oldEnd--
            newEnd--
        }
        val shift = newEnd - oldEnd
        return given.dismissed.mapNotNull { (span, word) ->
            when {
                span.to <= start -> Dismissed(span, word)
                span.from >= oldEnd -> Dismissed(Span(span.from + shift, span.to + shift), word)
                else -> null
            }
        }
    }

    companion object {
        fun new(today: LocalDate, due: LocalDate? = null, priority: Priority = Priority.NONE, projectId: String? = null, smart: Boolean = true) =
            TaskDraft(Given(today, smart = smart, projectId = projectId, defaultDue = due, defaultPriority = priority))

        /** To change a task. What its title says stays plain text, whatever it looks like. */
        fun editing(task: TaskItem, today: LocalDate): TaskDraft {
            var draft = TaskDraft(
                Given(
                    today, text = task.title.replace('\n', ' '), details = task.details, projectId = task.projectId,
                    notebookId = task.notebookId, picked = task.schedule,
                    pickedTags = task.tags, pickedPriority = task.priority,
                ),
            )
            // Dismissing one date can reveal another.
            while (true) draft = draft.dismiss(draft.words.lastOrNull() ?: return draft)
        }
    }
}
