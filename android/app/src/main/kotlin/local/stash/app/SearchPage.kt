package local.stash.app

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import local.stash.model.LibraryState
import local.stash.model.Note

/** Searches away from the screen's thread, once typing pauses. */
@Composable
fun rememberResults(state: LibraryState, query: String, limit: Int): List<Note> {
    val found by produceState(emptyList<Note>(), state, query) {
        delay(80)
        value = withContext(Dispatchers.Default) { state.search(query, limit).notes }
    }
    return found
}

@Composable
fun SearchPage(app: AppState, state: LibraryState) {
    var query by rememberSaveable { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    val focused = LocalFocusManager.current
    LaunchedEffect(Unit) { if (query.isEmpty()) focus.requestFocus() }
    Column(Modifier.fillMaxSize()) {
        Bar(null, onBack = { app.goBack() }) {
            Field(query, "Search notes", Modifier.weight(1f).focusRequester(focus), ImeAction.Search, { focused.clearFocus() }) { query = it }
            if (query.isNotEmpty()) IconButton(R.drawable.ic_x, "Clear") { query = "" }
        }
        Line()
        val found = rememberResults(state, query, 60)
        if (found.isEmpty() && query.isNotBlank()) {
            BasicText("Nothing found.", Modifier.padding(18.dp), StashType.body.copy(color = LocalStashColors.current.secondary))
        }
        LazyColumn(contentPadding = PaddingValues(horizontal = 18.dp)) { items(found, { it.id }) { NoteRow(app, state, it) } }
    }
}
