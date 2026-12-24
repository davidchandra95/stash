package local.stash.storage

import kotlinx.serialization.json.JsonElement
import local.stash.model.Priority
import local.stash.model.TaskFilter

private val filterId = Regex("[a-zA-Z0-9_-]{1,64}")

/** Same preference as src/projects/filters.ts. Skip a bad entry without losing the rest. */
internal fun readFilters(raw: JsonElement?): List<TaskFilter> {
    val seen = hashSetOf<String>()
    return raw.list.mapNotNull { row ->
        val id = row["id"].string?.takeIf(filterId::matches) ?: return@mapNotNull null
        val name = row["name"].string?.trim()?.take(TaskFilter.MAX_NAME).orEmpty()
        if (name.isEmpty() || !seen.add(id)) return@mapNotNull null
        TaskFilter(
            id, name,
            projects = row["projects"].strings.filter { it.length in 1..128 }.distinct().take(100).map { it.takeUnless { it == "inbox" } },
            tags = row["tags"].strings.map { it.trim().removePrefix("#").lowercase() }
                .filter { it.length in 1..50 && it.none(Char::isWhitespace) }.distinct().take(100),
            priorities = row["priorities"].list.mapNotNull { n -> Priority.entries.find { it.ordinal.toLong() == n.long } }.distinct(),
            dates = row["dates"].strings.mapNotNull { name -> TaskFilter.Date.entries.find { it.name.lowercase() == name } }.distinct(),
            status = TaskFilter.Status.entries.find { it.name.lowercase() == row["status"].string } ?: TaskFilter.Status.OPEN,
            notebookId = row["notebookId"].string?.takeIf { it.length in 1..128 },
        )
    }.take(TaskFilter.MAX_FILTERS)
}

internal fun TaskFilter.record() = jsonOf(
    "id" to id, "name" to name, "projects" to projects.map { it ?: "inbox" }, "tags" to tags,
    "priorities" to priorities.map { it.ordinal }, "dates" to dates.map { it.name.lowercase() },
    "status" to status.name.lowercase(),
).with("notebookId" to notebookId)
