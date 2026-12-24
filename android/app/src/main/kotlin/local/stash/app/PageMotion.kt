package local.stash.app

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.toSize
import local.stash.model.LibraryState
import local.stash.model.Note

/** Only navigation changes this key. Typing, scrolling, syncing and opening a menu do not. */
internal data class Page(
    val tab: Tab,
    val search: Boolean = false,
    val settings: SettingsPage? = null,
    val noteId: String? = null,
    val links: Int = 0,
    val taskId: String? = null,
    val projectId: String? = null,
    val habitId: String? = null,
    val pdf: String? = null,
    val linkedProject: String? = null,
) {
    private val depth get() = when {
        taskId != null -> if (noteId == null) 3 else 5 + 2 * links
        pdf != null && pdf != "list" -> if (noteId == null) 2 else 5 + 2 * links
        noteId != null && (settings == SettingsPage.WRITING || linkedProject != null) -> 5 + 2 * links
        noteId != null -> 4 + 2 * links
        pdf != null -> 1
        projectId != null || habitId != null -> 2
        settings == SettingsPage.MAIN || search -> 1
        settings != null -> 2
        else -> 0
    }

    fun motionFrom(old: Page, newNote: Boolean): Motion? = when {
        old == this -> null
        tab != old.tab -> if (tab.ordinal > old.tab.ordinal) Motion.NextTab else Motion.PreviousTab
        !newNote && (old.noteId == null) != (noteId == null) && linkedProject == null && old.linkedProject == null -> Motion.Cover
        depth < old.depth -> Motion.Back
        else -> Motion.Forward
    }
}

internal enum class Motion(val millis: Int, val rise: Int = 0, val startAlpha: Float = 0f) {
    Forward(220), Back(220), Cover(280, startAlpha = 0.3f),
    NextTab(TAB_ENTER_MS, rise = TAB_RISE_DP), PreviousTab(TAB_ENTER_MS, rise = TAB_RISE_DP),
}

private val ease = CubicBezierEasing(0.22f, 1f, 0.36f, 1f)

/** The phone's sheets and short messages rise 60 dp without moving the page underneath. */
@Composable
internal fun Modifier.riseOnOpen(millis: Int = 240): Modifier {
    val enabled = motionEnabled()
    val offset = remember { Animatable(if (enabled) 60f else 0f) }
    LaunchedEffect(enabled) {
        if (enabled) offset.animateTo(0f, tween(millis, easing = ease)) else offset.snapTo(0f)
    }
    return graphicsLayer { translationY = offset.value.dp.toPx() }
}

// Retain only geometry, never an old editor, view, or snapshot of the user's note.
private data class Title(val at: Offset, val scale: Float, val color: Color)

private class Anchors(val sharedId: String? = null, val progress: () -> Float = { 1f }) {
    // Crossfade to the actual content only as the moving cover reaches its destination.
    fun opacity(id: String): Float = if (sharedId == id) ((progress() - 0.94f) / 0.06f).coerceIn(0f, 1f) else 1f
    var origin = Offset.Zero
    val covers = mutableMapOf<String, Rect>()
    val titles = mutableMapOf<String, Title>()
}

private val LocalAnchors = staticCompositionLocalOf { Anchors() }

@Composable
internal fun Modifier.noteCover(id: String): Modifier {
    val anchors = LocalAnchors.current
    DisposableEffect(anchors, id) { onDispose { anchors.covers.remove(id) } }
    val positioned = onGloballyPositioned { anchors.covers[id] = Rect(it.positionInRoot(), it.size.toSize()) }
    return if (anchors.sharedId == id) positioned.graphicsLayer { alpha = anchors.opacity(id) } else positioned
}

@Composable
internal fun Modifier.noteTitle(id: String, size: Int, color: Color = LocalStashColors.current.ink, editor: Boolean = false): Modifier {
    val anchors = LocalAnchors.current
    DisposableEffect(anchors, id) { onDispose { anchors.titles.remove(id) } }
    // The editable title lives inside the native scroll view, below its top padding.
    val inset = if (editor) with(LocalDensity.current) { Offset(18.dp.toPx(), 6.dp.toPx()) } else Offset.Zero
    val positioned = onGloballyPositioned { anchors.titles[id] = Title(it.positionInRoot() + inset, size / 31f, color) }
    return if (!editor && anchors.sharedId == id) positioned.graphicsLayer { alpha = anchors.opacity(id) } else positioned
}

@Composable
internal fun editorTitleOpacity(id: String): () -> Float {
    val anchors = LocalAnchors.current
    return { anchors.opacity(id) }
}

private class Navigation(var page: Page, var anchors: Anchors)

@Composable
internal fun PageMotion(app: AppState, state: LibraryState, content: @Composable () -> Unit) {
    val open = app.note
    val page = Page(app.tab, app.isSearching, app.settings, open?.id, app.noteDepth, app.taskId, app.projectId, app.habits.openId,
        app.reader?.id ?: "list".takeIf { app.pdfList }, app.linkedProject)
    val previous = remember { Navigation(page, Anchors()) }
    val enabled = motionEnabled()
    val motion = remember(page, enabled) {
        if (enabled) page.motionFrom(previous.page, open?.isNew == true) else null
    }
    val source = remember(page, motion) {
        if (motion == Motion.Cover) {
            val id = open?.id ?: previous.page.noteId ?: return@remember null
            previous.anchors.covers[id]?.let { CoverStart(id, it, previous.anchors.titles[id]) }
        } else null
    }
    val progress = remember(page, motion) { Animatable(if (motion == null) 1f else 0f) }
    val anchors = remember(progress) {
        Anchors(source?.id) { progress.value }.also { it.origin = previous.anchors.origin }
    }
    SideEffect { previous.page = page; previous.anchors = anchors }
    LaunchedEffect(progress) {
        if (motion != null) progress.animateTo(1f, tween(motion.millis, easing = if (motion == Motion.Cover) ease else pageEaseOut))
    }

    Box(Modifier.fillMaxSize().clipToBounds().onGloballyPositioned { anchors.origin = it.positionInRoot() }) {
        CompositionLocalProvider(LocalAnchors provides anchors) {
            Box(Modifier.fillMaxSize().graphicsLayer {
                if (motion != null) {
                    val remaining = 1f - progress.value
                    translationY = motion.rise.dp.toPx() * remaining
                    // Leave the incoming page just visible while the title moves across it.
                    val fade = if (source == null) remaining else (remaining / 0.55f).coerceAtMost(1f)
                    alpha = 1f - (1f - motion.startAlpha) * fade
                } else {
                    translationY = 0f
                    alpha = 1f
                }
            }) { content() }
        }
        val moving by remember(progress) { derivedStateOf { progress.value < 1f } }
        if (source != null && moving) {
            val note = state.note(source.id)
            if (note != null && !note.isTrashed) {
                MovingCover(source, anchors, note, state)
            }
        }
    }
}

private data class CoverStart(val id: String, val cover: Rect, val title: Title?)

/** Move the same wave pattern and title between a card or row and the note header. */
@Composable
private fun MovingCover(from: CoverStart, to: Anchors, note: Note, state: LibraryState) {
    val tint = state.notebook(note.notebookIds.firstOrNull())?.tint
    Box(Modifier.fillMaxSize().graphicsLayer {
        val f = to.progress()
        // The receiving page reports its coordinates after its first layout.
        val target = to.covers[note.id] ?: from.cover.takeIf { f == 0f }
        alpha = if (target == null) 0f else 1f - to.opacity(note.id)
        if (target != null) {
            val bounds = lerp(from.cover, target, f)
            transformOrigin = TransformOrigin(0f, 0f)
            translationX = bounds.left - to.origin.x
            translationY = bounds.top - to.origin.y
            scaleX = bounds.width / size.width
            scaleY = bounds.height / size.height
            shape = RoundedCornerShape(12)
            clip = true
        }
    }.cover(tint, note.id))
    if (from.title == null || note.title.isEmpty()) return
    BasicText(note.title, Modifier.clearAndSetSemantics {}.graphicsLayer {
        val f = to.progress()
        val target = to.titles[note.id] ?: from.title.takeIf { f == 0f }
        alpha = if (target == null) 0f else 1f - to.opacity(note.id)
        if (target != null) {
            val at = lerp(from.title.at, target.at, f) - to.origin
            translationX = at.x
            translationY = at.y
            transformOrigin = TransformOrigin(0f, 0f)
            scaleX = from.title.scale + (target.scale - from.title.scale) * f
            scaleY = scaleX
        }
    }, StashType.title.copy(fontSize = 31.sp), maxLines = 1, overflow = TextOverflow.Ellipsis, color = {
        lerp(from.title.color, to.titles[note.id]?.color ?: from.title.color, to.progress())
    })
}
