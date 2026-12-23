package local.stash.app

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Typeface
import android.graphics.fonts.Font
import android.graphics.fonts.FontFamily
import android.graphics.fonts.FontStyle
import android.graphics.text.LineBreaker
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import local.stash.document.ListKind
import local.stash.document.Node
import local.stash.document.Transaction
import local.stash.document.isActive
import local.stash.document.isMarkActive
import local.stash.document.listKind
import local.stash.document.toggleHeading
import local.stash.document.toggleListKind
import local.stash.document.toggleMark
import local.stash.document.toggleQuote
import local.stash.editor.NoteLook
import local.stash.editor.NoteView
import local.stash.model.LibraryState
import local.stash.model.NoteStatus

@Composable
fun NotePage(app: AppState, state: LibraryState, open: OpenNote) {
    val note = state.note(open.id) ?: return
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    var isWriting by remember { mutableStateOf(false) }
    var page by remember { mutableStateOf<NoteScroll?>(null) }
    Column(Modifier.fillMaxSize()) {
        Bar(null, onBack = { app.goBack() }) {
            Box(Modifier.weight(1f), Alignment.Center) {
                var hasMenu by remember { mutableStateOf(false) }
                Pill(notebook?.name ?: "No notebook", thumb = { Thumb(notebook?.tint, open.id, 25.dp) }) { hasMenu = true }
                if (hasMenu) Menu({ hasMenu = false }) {
                    NotebookItems(app, notebook?.id) {
                        hasMenu = false
                        app.move(open.id, it)
                    }
                }
            }
            Box {
                var hasMenu by remember { mutableStateOf(false) }
                IconButton(R.drawable.ic_ellipsis, "Note actions") { hasMenu = true }
                if (hasMenu) NoteMenu(app, open.id) { hasMenu = false }
            }
        }
        val colors = LocalStashColors.current
        val context = LocalContext.current
        val look = remember(colors, context) { colors.look(context) }
        // Another version of the note, for example after a conflict, gets a new view.
        key(open, look) {
            AndroidView(
                { NoteScroll(it, open, look, colors) { value -> isWriting = value }.also { view -> page = view } },
                Modifier.weight(1f).fillMaxWidth().clipToBounds(),
            )
        }
        val words = remember(open) { mutableStateOf<Int?>(null) }
        LaunchedEffect(open, open.version) {
            if (words.value != null) delay(600)
            val doc = open.editor.state.doc
            words.value = withContext(Dispatchers.Default) { countWords(doc) }
        }
        LaunchedEffect(page, note, words.value) {
            val count = words.value ?: return@LaunchedEffect
            page?.details?.text = listOfNotNull(
                "Edited ${ago(note.updated).lowercase()}", if (count == 1) "1 word" else "$count words",
                note.status?.takeIf { it != NoteStatus.ACTIVE }?.label, note.tags.takeIf { it.isNotEmpty() }?.joinToString(" ") { "#$it" },
            ).joinToString(" · ")
        }
        val hasKeyboard = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        val view = page
        if (isWriting && hasKeyboard && view != null) FormatBar(open, view)
    }
}

private fun countWords(doc: Node): Int {
    var count = 0
    doc.descendants { node, _, _, _ ->
        if (node.isTextblock) count += node.textContent.splitToSequence(' ', '\n', '\t', '\u00A0').count { it.isNotEmpty() }
        !node.isTextblock
    }
    return count
}

private fun StashColors.look(context: Context) = NoteLook(
    context, ink.toArgb(), secondary.toArgb(), fill.toArgb(), line.toArgb(), accent.toArgb(), highlight.toArgb(),
    checked = if (isDark) 0xFF5C74E8.toInt() else ink.toArgb(), typeface = { figtree(context, it) },
)
private fun figtree(context: Context, weight: Int): Typeface {
    val font = Font.Builder(context.resources, R.font.figtree).setWeight(weight).setFontVariationSettings("'wght' $weight").build()
    // Letters it doesn't have come from the system.
    return Typeface.CustomFallbackBuilder(FontFamily.Builder(font).build()).setSystemFallback("sans-serif").setStyle(FontStyle(weight, FontStyle.FONT_SLANT_UPRIGHT)).build()
}

/** The title, a line of details and the text, which scroll together. */
@SuppressLint("ViewConstructor")
class NoteScroll(context: Context, open: OpenNote, look: NoteLook, colors: StashColors, onWriting: (Boolean) -> Unit) : ScrollView(context) {
    val note = NoteView(context, open.editor, look)
    val details = TextView(context)
    private val title = EditText(context)

    init {
        val dp = { value: Int -> (value * look.density).toInt() }
        isFillViewport = true
        clipToPadding = false
        title.apply {
            background = null
            setPadding(0, dp(6), 0, 0)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_CAP_SENTENCES or InputType.TYPE_TEXT_FLAG_AUTO_CORRECT
            setHorizontallyScrolling(false)
            maxLines = Int.MAX_VALUE
            imeOptions = EditorInfo.IME_ACTION_NEXT or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            // A pasted title stays on one line.
            filters = arrayOf(InputFilter { text, from, to, _, _, _ ->
                text.subSequence(from, to).takeIf { '\n' in it }?.toString()?.replace('\n', ' ')
            })
            typeface = look.font(750, false, false)
            textSize = 31f
            letterSpacing = -0.03f
            setLineSpacing(0f, 0.95f)
            breakStrategy = LineBreaker.BREAK_STRATEGY_SIMPLE
            setTextColor(look.ink)
            setHintTextColor(look.secondary)
            hint = "Title"
            isSaveEnabled = false
            setText(open.title)
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(text: CharSequence, start: Int, count: Int, after: Int) = Unit
                override fun onTextChanged(text: CharSequence, start: Int, before: Int, count: Int) = Unit
                override fun afterTextChanged(text: Editable) = open.rename(text.toString())
            })
            setOnEditorActionListener { _, action, event ->
                val isNext = action == EditorInfo.IME_ACTION_NEXT || event?.keyCode == android.view.KeyEvent.KEYCODE_ENTER
                if (isNext) note.text.requestFocus()
                isNext
            }
        }
        details.apply {
            typeface = look.font(400, false, false)
            textSize = 14f
            setTextColor(look.secondary)
            setPadding(0, dp(8), 0, dp(18))
        }
        note.text.hint = "Start writing"
        note.onUpdate = { open.updated() }
        val column = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.TOP
            setPadding(dp(18), 0, dp(18), dp(24))
            // Otherwise Android puts the caret in the title of every note that is opened.
            isFocusableInTouchMode = true
            addView(title, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
            addView(details, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
            addView(note, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT, 1f))
        }
        addView(column, LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        setBackgroundColor(colors.background.toArgb())
        viewTreeObserver.addOnGlobalFocusChangeListener { _, _ -> onWriting(note.hasFocus()) }
        if (open.isNew && !open.isChanged) post {
            val first = if (open.title.isEmpty()) title else note.text
            first.requestFocus()
            context.getSystemService(InputMethodManager::class.java).showSoftInput(first, 0)
        }
    }
    /** Android would show as much of the whole text as fits, and scroll away from the caret for it. */
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        val at = scrollY
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        scrollTo(0, at)
        val field = findFocus() as? EditText ?: return
        post { field.bringPointIntoView(field.selectionEnd) }
    }
    /** A keyboard without a text to type in would stay open. */
    override fun onDetachedFromWindow() {
        if (hasFocus()) hideKeyboard()
        super.onDetachedFromWindow()
    }
    fun hideKeyboard() {
        context.getSystemService(InputMethodManager::class.java).hideSoftInputFromWindow(windowToken, 0)
    }
}

private class Format(val label: String, @param:DrawableRes val icon: Int, val isOn: Transaction.() -> Boolean, val toggle: Transaction.() -> Boolean)
private fun mark(label: String, @DrawableRes icon: Int, name: String) = Format(label, icon, { isMarkActive(name) }, { toggleMark(name) })
private fun list(label: String, @DrawableRes icon: Int, kind: ListKind) =
    Format(label, icon, { selection.start.let { at -> (0..at.depth).any { at.node(it).listKind == kind } } }, { toggleListKind(kind) })
private val formats = listOf(
    Format("Heading", R.drawable.ic_heading_2, { isActive("heading") }, { toggleHeading(2) }),
    list("Checklist", R.drawable.ic_list_checks, ListKind.TASK),
    list("Bullets", R.drawable.ic_list, ListKind.BULLET),
    list("Numbers", R.drawable.ic_list_ordered, ListKind.NUMBER),
    Format("Quote", R.drawable.ic_quote, { selection.start.let { at -> (0..at.depth).any { at.node(it).type.name == "blockquote" } } }, { toggleQuote() }),
    mark("Bold", R.drawable.ic_bold, "bold"),
    mark("Italic", R.drawable.ic_italic, "italic"),
    mark("Underline", R.drawable.ic_underline, "underline"),
    mark("Strikethrough", R.drawable.ic_strikethrough, "strike"),
    mark("Highlight", R.drawable.ic_highlighter, "highlight"),
)

@Composable
private fun FormatBar(open: OpenNote, page: NoteScroll) {
    val fill = if (LocalStashColors.current.isDark) Color(0xFF2D2D31) else Color(0xFF0C0C0D)
    // Reading the version makes the bar follow the caret.
    open.version
    Row(
        Modifier.padding(8.dp).fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(fill).padding(4.dp), verticalAlignment = Alignment.CenterVertically,
    ) {
        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(2.dp)) {
            for (format in formats) BarButton(format.icon, format.label, open.editor.ask(format.isOn)) { page.note.perform(format.toggle) }
            BarButton(R.drawable.ic_undo_2, "Undo", isEnabled = open.editor.canUndo) { page.note.undo() }
            BarButton(R.drawable.ic_redo_2, "Redo", isEnabled = open.editor.canRedo) { page.note.redo() }
        }
        BarButton(R.drawable.ic_chevron_down, "Hide keyboard") { page.hideKeyboard() }
    }
}
@Composable
private fun BarButton(@DrawableRes icon: Int, label: String, isOn: Boolean = false, isEnabled: Boolean = true, onClick: () -> Unit) = Box(
    // The caret stays in the note.
    Modifier.focusProperties { canFocus = false }.size(48.dp).clip(RoundedCornerShape(14.dp)).background(if (isOn) Color(0x2EFFFFFF) else Color.Transparent)
        .clickable(isEnabled, role = Role.Button, onClick = onClick).semantics { contentDescription = label; selected = isOn },
    Alignment.Center,
) { Icon(icon, tint = if (isEnabled) Color.White else Color(0x66FFFFFF)) }
