package local.stash.app

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import local.stash.model.LibraryState
import local.stash.model.Note

@Composable
fun HomePage(app: AppState, state: LibraryState) {
    val colors = LocalStashColors.current
    var words by rememberSaveable { mutableStateOf("") }
    val query = words.trim()
    fun write() {
        if (query.isEmpty()) return
        words = ""
        app.newNote(query)
    }
    Column(Modifier.fillMaxSize()) {
        Bar(null) {
            BasicText(
                LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE, d MMMM")), Modifier.weight(1f), StashType.button.copy(color = colors.secondary),
            )
            IconButton(R.drawable.ic_search, "Search") { app.isSearching = true }
        }
        Column(Modifier.verticalScroll(rememberScrollState()).padding(start = 18.dp, end = 18.dp, bottom = 24.dp)) {
            BasicText(
                "What’s on your mind?", Modifier.padding(top = 4.dp, bottom = 16.dp).semantics { heading() }, StashType.hero.copy(color = colors.ink),
            )
            Row(
                Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(colors.fill).padding(start = 18.dp, end = 6.dp, top = 6.dp, bottom = 6.dp),
                Arrangement.spacedBy(8.dp), Alignment.CenterVertically,
            ) {
                Field(words, "Note or search", Modifier.weight(1f), ImeAction.Go, ::write) { words = it }
                val canGo = query.isNotEmpty()
                Box(
                    Modifier.size(48.dp).clip(RoundedCornerShape(14.dp)).background(if (canGo) colors.ink else colors.pressed)
                        .clickable(canGo, role = Role.Button, onClick = ::write).semantics { contentDescription = "New note" },
                    Alignment.Center,
                ) { Icon(R.drawable.ic_arrow_right, tint = if (canGo) colors.background else colors.secondary) }
            }
            if (query.isEmpty()) Recent(app, state) else Suggestions(app, state, query, ::write)
        }
    }
}

@Composable
private fun Suggestions(app: AppState, state: LibraryState, query: String, write: () -> Unit) {
    val colors = LocalStashColors.current
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = write).heightIn(min = 60.dp), Arrangement.spacedBy(13.dp), Alignment.CenterVertically,
    ) {
        Box(Modifier.size(44.dp).clip(RoundedCornerShape(11.dp)).background(colors.pressed), Alignment.Center) { Icon(R.drawable.ic_file_text) }
        BasicText("New note “$query”", Modifier.weight(1f), StashType.button.copy(color = colors.ink), maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
    Line()
    for (note in rememberResults(state, query, 4)) NoteRow(app, state, note)
}

@Composable
private fun Recent(app: AppState, state: LibraryState) {
    val recent = state.recentNotes.filter { !it.isLinked }
    val quick = recent.filter { it.isQuickAccess }
    if (quick.isNotEmpty()) {
        Row(Modifier.padding(top = 10.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(7.dp)) {
            for (note in quick) {
                val tint = state.notebook(note.notebookIds.firstOrNull())?.tint
                Pill(note.displayTitle, thumb = { Thumb(tint, note.id, 25.dp) }) { app.open(note.id) }
            }
        }
    }
    val last = recent.firstOrNull() ?: return BasicText(
        "Your notes show up here.", Modifier.padding(top = 32.dp), StashType.body.copy(color = LocalStashColors.current.secondary),
    )
    Heading("Pick up where you left off")
    Lead(app, state, last)
    if (recent.size > 1) {
        Heading("Recent notes", "All notes") { app.select(Tab.Notes) }
        for (note in recent.subList(1, minOf(6, recent.size))) NoteRow(app, state, note)
    }
}

@Composable
private fun Heading(title: String, action: String? = null, onAction: () -> Unit = {}) {
    val colors = LocalStashColors.current
    Row(Modifier.fillMaxWidth().padding(top = 18.dp).heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
        BasicText(title, Modifier.weight(1f).semantics { heading() }, StashType.section.copy(color = colors.ink))
        if (action != null) {
            Box(Modifier.heightIn(min = 48.dp).clickable(role = Role.Button, onClick = onAction), Alignment.Center) {
                BasicText(action, style = StashType.button.copy(color = colors.secondary, fontSize = 15.sp))
            }
        }
    }
}

@Composable
private fun Lead(app: AppState, state: LibraryState, note: Note) {
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    Box(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).clickable { app.open(note.id) }.cover(notebook?.tint, note.id).heightIn(min = 196.dp),
    ) {
        val ink = notebook?.tint.shades.ink
        Column(Modifier.padding(start = 20.dp, end = 20.dp, top = 18.dp, bottom = 60.dp)) {
            BasicText(note.displayTitle, style = StashType.title.copy(color = ink, lineHeight = 30.sp), maxLines = 3, overflow = TextOverflow.Ellipsis)
            if (note.text.isNotEmpty()) {
                BasicText(
                    note.text.take(200), Modifier.padding(top = 7.dp), StashType.small.copy(color = ink, fontSize = 15.sp), maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        BasicText(
            listOfNotNull(notebook?.name, ago(note.updated).lowercase()).joinToString(", "),
            Modifier.align(Alignment.BottomStart).padding(start = 20.dp, bottom = 14.dp), StashType.label.copy(color = Color.White, fontSize = 14.sp),
        )
    }
}
