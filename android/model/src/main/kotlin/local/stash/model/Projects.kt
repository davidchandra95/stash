package local.stash.model

import java.time.LocalDate

/** In the order lists sort them. [id] is how the library stores it. */
enum class ProjectStatus(val id: String, val label: String, val tint: Tint) {
    ACTIVE("active", "Active", Tint.BLUE),
    PLANNED("planned", "Planned", Tint.VIOLET),
    ON_HOLD("on_hold", "On hold", Tint.AMBER),
    DONE("done", "Done", Tint.TEAL),
    CANCELLED("cancelled", "Cancelled", Tint.GREY),
}

data class Project(
    val id: String = newId(),
    val name: String,
    val tint: Tint,
    val details: String = "",
    val status: ProjectStatus = ProjectStatus.ACTIVE,
    val start: LocalDate? = null,
    val end: LocalDate? = null,
    val notebookId: String? = null,
)

enum class ProjectHealth(val label: String, val tint: Tint) {
    OVERDUE("Overdue", Tint.CORAL), AT_RISK("At risk", Tint.AMBER), ON_TRACK("On track", Tint.TEAL)
}

/** A project with everything counted from its tasks. */
data class ProjectSummary(val project: Project, val done: Int, val total: Int, val health: ProjectHealth?) {
    val open: Int get() = total - done
    /** Null without tasks. */
    val ratio: Double? get() = if (total == 0) null else done.toDouble() / total

    companion object {
        fun of(project: Project, done: Int, total: Int, today: LocalDate) =
            ProjectSummary(project, done, total, health(project, done, total, today))

        /** Only active projects with an end date have one. Behind means progress trails the time gone by over 15%. */
        private fun health(project: Project, done: Int, total: Int, today: LocalDate): ProjectHealth? {
            val end = project.end
            if (project.status != ProjectStatus.ACTIVE || end == null) return null
            if (today > end) return ProjectHealth.OVERDUE
            if (project.start == null || total == 0) return ProjectHealth.ON_TRACK
            val span = project.start.daysUntil(end)
            val elapsed = when {
                span > 0 -> (project.start.daysUntil(today).toDouble() / span).coerceIn(0.0, 1.0)
                today >= end -> 1.0
                else -> 0.0
            }
            return if (elapsed - done.toDouble() / total > 0.15) ProjectHealth.AT_RISK else ProjectHealth.ON_TRACK
        }
    }
}

enum class ProjectSort {
    HEALTH, NAME, STATUS, END, PROGRESS;

    /** Projects missing the value always come last. */
    fun sorted(rows: List<ProjectSummary>, descending: Boolean = false): List<ProjectSummary> = when (this) {
        HEALTH -> rows.by(descending) { it.health }
        NAME -> rows.by(descending) { it.project.name.lowercase() }
        STATUS -> rows.by(descending) { it.project.status }
        END -> rows.by(descending) { it.project.end }
        PROGRESS -> rows.by(descending) { it.ratio }
    }
    private fun <T : Comparable<T>> List<ProjectSummary>.by(descending: Boolean, value: (ProjectSummary) -> T?): List<ProjectSummary> {
        val order = if (descending) reverseOrder<T>() else naturalOrder()
        var result = compareBy(nullsLast(order), value)
        // Equal health: the sooner deadline first.
        if (this@ProjectSort == HEALTH) result = result.thenBy(nullsLast()) { row -> row.project.end.takeIf { row.health != null } }
        return sortedWith(result.thenBy(NameOrder()) { it.project.name })
    }
}

/** Whole months around every dated project and today, with one to spare on each side. */
data class ProjectTimeline(val start: LocalDate, val end: LocalDate) {
    val days: Int get() = start.daysUntil(end) + 1
    /** The first day of each month. */
    val months: List<LocalDate> get() = generateSequence(start) { it.plusMonths(1) }.takeWhile { it <= end }.toList()

    companion object {
        /** Null when no project has a date. */
        fun of(projects: List<Project>, today: LocalDate): ProjectTimeline? {
            val dates = projects.flatMap { listOfNotNull(it.start, it.end) }.ifEmpty { return null } + today
            return ProjectTimeline(
                dates.min().withDayOfMonth(1).minusMonths(1), dates.max().withDayOfMonth(1).plusMonths(2).minusDays(1),
            )
        }
    }
}
