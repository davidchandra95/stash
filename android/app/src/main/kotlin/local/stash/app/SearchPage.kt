package local.stash.app

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import local.stash.storage.PdfFile
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import local.stash.model.LibraryState
import local.stash.model.Project

/** Searches away from the screen's thread, once typing pauses. */
@Composable
fun rememberResults(state: LibraryState, query: String, limit: Int): LibraryState.Results {
    val found by produceState(LibraryState.Results(), state, query) {
        delay(80)
        value = withContext(Dispatchers.Default) { state.search(query, limit) }
    }
    return found
}

private data class PdfResults(val books: List<PdfFile> = emptyList(), val looking: Boolean = false, val incomplete: Boolean = false)

@Composable
private fun searchPdfs(app: AppState, query: String): PdfResults {
    val results by produceState(PdfResults(), query) {
        value = PdfResults(looking = query.isNotBlank())
        if (query.isBlank()) return@produceState
        delay(300)
        try {
            val terms = query.trim().split(Regex("\\s+"))
            val books = app.storage.pdfs.list()
            val titles = books.filter { book -> terms.all { book.name.contains(it, ignoreCase = true) } }
            value = PdfResults(titles, looking = pdfTextAvailable)
            if (pdfTextAvailable) for (book in books) {
                ensureActive()
                if (!book.available || book in titles) continue
                val missing = terms.filterNot { book.name.contains(it, ignoreCase = true) }
                try {
                    val page = app.storage.pdfs.source(book).firstMatch(missing) ?: continue
                    value = value.copy(books = value.books + book.copy(page = page, x = 0f, y = 0f))
                } catch (error: CancellationException) {
                    throw error
                } catch (_: Exception) {
                    value = value.copy(incomplete = true)
                }
            }
            value = value.copy(looking = false)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            value = PdfResults(incomplete = true)
        }
    }
    return results
}

@Composable
fun SearchPage(app: AppState, state: LibraryState) {
    var query by rememberSaveable { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    val focused = LocalFocusManager.current
    LaunchedEffect(Unit) { if (query.isEmpty()) focus.requestFocus() }
    Column(Modifier.fillMaxSize()) {
        Bar(null, onBack = { app.goBack() }) {
            Field(query, "Search everything", Modifier.weight(1f).focusRequester(focus), ImeAction.Search, { focused.clearFocus() }, style = StashType.searchField) { query = it }
            if (query.isNotEmpty()) IconButton(R.drawable.ic_x, "Clear") { query = "" }
        }
        Line()
        val found = rememberResults(state, query, if (query.isBlank()) 6 else 60)
        val pdfs = searchPdfs(app, query)
        val today = currentDay()
        var dateId by rememberSaveable { mutableStateOf<String?>(null) }
        dateId?.let { state.task(it) }?.let { TaskDateSheet(app, it, WhenPage.DATE) { dateId = null } }
        if (found.isEmpty && pdfs.books.isEmpty() && !pdfs.looking && query.isNotBlank()) {
            BasicText("Nothing found.", Modifier.padding(18.dp), StashType.message.copy(color = LocalStashColors.current.secondary))
        }
        LazyColumn(contentPadding = PaddingValues(start = StashSize.pageInset, end = StashSize.pageInset, bottom = 72.dp)) {
            if (found.notes.isNotEmpty()) item { Heading(if (query.isBlank()) "Recent notes" else "Notes") }
            items(found.notes, { "note:${it.id}" }) { NoteRow(app, state, it) }
            if (found.tasks.isNotEmpty()) item { Heading("Tasks") }
            items(found.tasks, { "task:${it.id}" }) { TaskRow(app, state, it, today, true) { dateId = it.id } }
            if (found.projects.isNotEmpty()) item { Heading("Projects") }
            items(found.projects, { "project:${it.id}" }) { ProjectResult(app, it) }
            if (pdfs.books.isNotEmpty()) item { Heading("PDFs") }
            items(pdfs.books, { "pdf:${it.id}" }) { PdfRow(app, it) }
            if (pdfs.looking || pdfs.incomplete) item {
                BasicText(if (pdfs.looking) "Searching PDFs…" else "Couldn’t search all PDFs.",
                    Modifier.padding(vertical = 12.dp), StashType.small.copy(color = LocalStashColors.current.secondary))
            }
            if (found.habits.isNotEmpty()) item { Heading("Habits") }
            items(found.habits, { "habit:${it.id}" }) { HabitResult(app, it) }
        }
    }
}

@Composable
internal fun ProjectResult(app: AppState, project: Project) {
    Row(Modifier.fillMaxWidth().clickable(role = Role.Button) { app.projectId = project.id }.heightIn(min = StashSize.resultRow),
        Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
        Thumb(project.tint, project.id, StashSize.resultThumb)
        BasicText(project.name, style = StashType.resultTitle.copy(color = LocalStashColors.current.ink))
    }
}
