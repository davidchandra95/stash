package local.stash.app

import android.view.View
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import local.stash.editor.Match

@Composable
fun FindBar(open: OpenNote, page: NoteScroll?, onClose: () -> Unit) {
    val colors = LocalStashColors.current
    val focus = remember { FocusRequester() }
    var query by rememberSaveable(open.id) { mutableStateOf("") }
    // The note can still be edited with Find open. Ignore changes to just the caret.
    open.version
    val expanded = query.isNotEmpty()
    DisposableEffect(page, expanded) {
        if (expanded) page?.note?.previewHidden = true
        onDispose { if (expanded) page?.note?.previewHidden = false }
    }
    // Wait until the expanded text and any newly visible table cells are ready.
    val search = if (expanded && page?.note?.previewHidden == true) {
        remember(page, open.editor.state.doc) { page.note.search() }
    } else null
    var results by remember(search, query) { mutableStateOf<List<Match>?>(null) }
    var index by rememberSaveable(open.id, query) { mutableIntStateOf(0) }
    var focused by remember { mutableStateOf(false) }
    val count = results?.size ?: 0

    BackHandler(onBack = onClose)
    LaunchedEffect(Unit) { focus.requestFocus() }
    DisposableEffect(search) { onDispose { search?.clear() } }
    LaunchedEffect(search, query) {
        if (search == null) return@LaunchedEffect
        search.clear()
        if (query.isEmpty()) return@LaunchedEffect
        val value = query
        val found = withContext(Dispatchers.Default) { search.find(value) }
        search.highlight(found)
        index = index.coerceAtMost(found.lastIndex.coerceAtLeast(0))
        results = found
        // Updating results while typing in the note must not scroll away from the caret.
        found.getOrNull(index)?.let { search.show(it, if (focused) page else null) }
    }
    fun show(at: Int) {
        index = at
        if (page != null) results?.getOrNull(at)?.let { search?.show(it, page) }
    }
    fun next() {
        if (count > 0) show((index + 1) % count)
    }
    // Keep the current result visible when the keyboard opens or the phone rotates.
    DisposableEffect(page, search, focused, query) {
        val listener = View.OnLayoutChangeListener { _, _, top, _, bottom, _, oldTop, _, oldBottom ->
            if (focused && bottom - top != oldBottom - oldTop) show(index)
        }
        page?.addOnLayoutChangeListener(listener)
        onDispose { page?.removeOnLayoutChangeListener(listener) }
    }

    Row(
        Modifier.fillMaxWidth().padding(start = 12.dp, end = 12.dp, bottom = 8.dp)
            .background(colors.fill, RoundedCornerShape(14.dp)).padding(start = 14.dp, end = 4.dp),
        Arrangement.spacedBy(4.dp), Alignment.CenterVertically,
    ) {
        Field(query, "Find in note", Modifier.weight(1f).focusRequester(focus).onFocusChanged { focused = it.isFocused }, ImeAction.Search, ::next) { query = it }
        BasicText(
            when {
                results == null -> ""
                count == 0 -> "None"
                else -> "${index + 1} of $count"
            },
            Modifier.semantics { liveRegion = LiveRegionMode.Polite },
            style = StashType.small.copy(color = colors.secondary),
        )
        IconButton(R.drawable.ic_chevron_right, "Next match", onClick = ::next)
        IconButton(R.drawable.ic_x, "Close find", onClick = onClose)
    }
}
