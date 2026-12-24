package local.stash.app

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Rect
import android.graphics.Typeface
import android.graphics.drawable.GradientDrawable
import android.graphics.fonts.Font
import android.graphics.fonts.FontFamily
import android.graphics.fonts.FontStyle
import android.graphics.text.LineBreaker
import android.net.Uri
import android.text.Editable
import android.text.InputFilter
import android.text.InputType
import android.text.TextWatcher
import android.view.Gravity
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.view.WindowInsets
import android.view.WindowInsetsAnimation
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.annotation.DrawableRes
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCompositionContext
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import java.lang.ref.Reference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import local.stash.document.EditorQuery
import local.stash.document.LinkTarget
import local.stash.document.ListKind
import local.stash.document.Node
import local.stash.document.NoteImage
import local.stash.document.Transaction
import local.stash.document.Selection
import local.stash.document.finishCellSelection
import java.time.LocalDateTime
import java.time.format.DateTimeFormatter
import local.stash.document.insertDivider
import local.stash.document.insertSection
import local.stash.document.inSection
import local.stash.document.unwrapSection
import local.stash.document.setBlock
import local.stash.document.isNumberedHeading
import local.stash.document.insertTable
import local.stash.document.isInTable
import local.stash.document.insertNoteLink
import local.stash.document.isActive
import local.stash.document.isMarkActive
import local.stash.document.linkQuery
import local.stash.document.linkTarget
import local.stash.document.listKind
import local.stash.document.noteInLink
import local.stash.document.removeLink
import local.stash.document.setLink
import local.stash.document.toggleHeading
import local.stash.document.toggleListKind
import local.stash.document.toggleMark
import local.stash.document.toggleQuote
import local.stash.editor.NoteActions
import local.stash.editor.NoteLink
import local.stash.editor.NoteLook
import local.stash.editor.NoteView
import local.stash.model.LibraryState
import local.stash.model.Note
import local.stash.model.NoteStatus

@Composable
fun NotePage(app: AppState, state: LibraryState, open: OpenNote, compact: Boolean) {
    val note = state.note(open.id) ?: return
    val notebook = state.notebook(note.notebookIds.firstOrNull())
    var contents by rememberSaveable(open.id) { mutableStateOf(false) }
    var reference by rememberSaveable(open.id) { mutableStateOf<Int?>(null) }
    var numbering by rememberSaveable(open.id) { mutableStateOf<Int?>(null) }
    var finding by rememberSaveable(open.id) { mutableStateOf(false) }
    var isWriting by remember { mutableStateOf(false) }
    var page by remember { mutableStateOf<NoteScroll?>(null) }
    Column(Modifier.fillMaxSize()) {
        // With the landscape keyboard up, leave room to see the result below Find.
        val header = if (isWriting || finding) Modifier.followKeyboard(collapseOnShortScreen = true) else Modifier
        Bar(null, modifier = header, onBack = { if (finding) finding = false else app.goBack() }) {
            Box(Modifier.weight(1f), Alignment.Center) {
                var hasMenu by remember { mutableStateOf(false) }
                Pill(notebook?.name ?: "No notebook", chevron = true, thumb = { Thumb(notebook?.tint, open.id, StashSize.menuThumb, Modifier.noteCover(open.id)) }) { hasMenu = true }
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
                if (hasMenu) NoteMenu(app, open.id, onFind = { finding = true }, onContents = { contents = true }) { hasMenu = false }
            }
        }
        if (finding) FindBar(open, page) { finding = false }
        val colors = LocalStashColors.current
        val context = LocalContext.current
        val look = remember(colors, context, app.writing) { colors.look(context, app.writing) }
        val reading = rememberCoroutineScope()
        /** The note can be shown in another view by the time the pictures are read. */
        val shown by rememberUpdatedState(page)
        fun add(pictures: List<Uri>, permission: Any? = null) {
            reading.launch {
                val found = ArrayList<NoteImage>()
                var problem: String? = null
                withContext(Dispatchers.IO) {
                    for (uri in pictures) try {
                        found += context.contentResolver.readPicture(uri)
                    } catch (error: PictureError) {
                        problem = error.message
                    }
                    // Android lets us read them for as long as this is kept.
                    Reference.reachabilityFence(permission)
                }
                // Another note may have been opened by now.
                if (app.note?.id != open.id) return@launch app.say("The picture was not added, because the note was closed.")
                if (found.isNotEmpty() && shown?.note?.insertPictures(found) == false) problem = "Pictures can’t go inside code."
                problem?.let { app.say(it) }
            }
        }
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { if (it.isNotEmpty()) add(it) }
        val actions = object : NoteActions {
            override fun reference(position: Int) { reference = position }
            override fun numbering(position: Int) { numbering = position }
            override fun taskTitle(id: String) = app.library.state.task(id)?.title
            override fun title(note: String) = app.library.state.note(note)?.displayTitle
            override fun open(link: NoteLink) = app.follow(link, open.id, context)
            override fun addPictures(from: List<Uri>, permission: Any?) = add(from, permission)
        }
        // Another version of the note, for example after a conflict, gets a new view.
        val titleOpacity = editorTitleOpacity(open.id)
        val words = remember(open) { mutableStateOf<Int?>(null) }
        val latestNote by rememberUpdatedState(note)
        val parent = rememberCompositionContext()
        key(open, look) {
            AndroidView(
                { context ->
                    NoteScroll(context, open, look, colors, actions) { value -> isWriting = value }.also { view ->
                        page = view
                        view.details.setParentCompositionContext(parent)
                        view.details.setContent { NoteDetails(latestNote, words.value) }
                    }
                },
                Modifier.weight(1f).fillMaxWidth().clipToBounds().noteTitle(open.id, 31, editor = true),
                update = { it.title.alpha = titleOpacity() },
            )
        }
        LaunchedEffect(open, open.version) {
            if (words.value != null) delay(600)
            val doc = open.editor.state.doc
            words.value = withContext(Dispatchers.Default) { countWords(doc) }
        }
        val hasKeyboard = keyboardOpen()
        val view = page
        if (view != null && open.choosingNoteLink) {
            NoteLinkPicker(state, open.id, close = { open.finishNoteLink(null) }) { chosen ->
                if (open.finishNoteLink(chosen)) {
                    view.note.home()?.let { field ->
                        field.requestFocus()
                        field.post { field.windowInsetsController?.show(WindowInsets.Type.ime()) }
                    }
                } else app.say("The note changed. Choose the link again.")
            }
        }
        if (view != null && contents) NoteContents(app, state, view, words.value) { contents = false }
        if (view != null) reference?.let { pos -> ReferenceMenu(app, open, view, pos) { reference = null } }
        if (view != null) numbering?.let { pos -> Numbering(view.note, pos) { numbering = null } }
        var link by remember(open) { mutableStateOf<LinkTarget?>(null) }
        LaunchedEffect(isWriting, hasKeyboard) {
            if ((!isWriting || !hasKeyboard) && open.editor.state.selection.kind == Selection.Kind.CELLS) {
                view?.note?.perform { finishCellSelection() }
            }
        }
        if (isWriting && hasKeyboard && view != null && !(finding && compact)) Column(Modifier.followKeyboard()) {
            fun pickNote(command: EditorQuery? = null) {
                view.note.home()?.finishComposing()
                if (open.beginNoteLink(command)) view.hideKeyboard() else app.say("A link can’t go here.")
            }
            // Reading the version makes these follow the caret.
            open.version
            val linkQuery = open.editor.state.linkQuery
            if (linkQuery == null) EditorSuggestions(app, state, open, view, compact, ::pickNote) {
                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }
            linkQuery?.let { query ->
                LinkOptions(app, state, open, query) { id, title ->
                    open.editor.closeUndoGroup()
                    view.note.perform { insertNoteLink(id, title, query.from, query.to) }
                    open.editor.closeUndoGroup()
                }
            }
            FormatBar(open, view, compact, onTask = { app.startTask(from = open) }, onNoteLink = { pickNote() },
                onLink = { link = open.editor.state.linkTarget ?: return@FormatBar app.say("A link can’t go here.") }) {
                picker.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly))
            }
        }
        val target = link
        if (target != null && view != null) {
            fun change(edit: Transaction.() -> Boolean) {
                link = null
                open.editor.closeUndoGroup()
                view.note.perform(edit)
                open.editor.closeUndoGroup()
            }
            LinkForm(
                target,
                onOpen = { link = null; app.follow(noteInLink(it)?.let(NoteLink::Note) ?: NoteLink.Address(it), open.id, context) },
                onSave = { text, href -> change { setLink(target, text, href) } },
                onRemove = { change { removeLink(target) } },
                onClose = { link = null },
            )
        }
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

private fun StashColors.look(context: Context, writing: Writing) = NoteLook(
    context, ink.toArgb(), secondary.toArgb(), fill.toArgb(), line.toArgb(), accent.toArgb(), highlight.toArgb(),
    checked = if (isDark) accent.toArgb() else ink.toArgb(), bodySize = writing.size.sp, lineSpacing = writing.spacing.ratio,
    page = background.toArgb(),
    typeface = { weight ->
        when (writing.font) {
            Writing.Font.SANS -> figtree(context, weight)
            Writing.Font.SERIF -> Typeface.create(Typeface.SERIF, weight, false)
            Writing.Font.MONO -> Typeface.create(Typeface.MONOSPACE, weight, false)
        }
    },
)
private fun figtree(context: Context, weight: Int): Typeface {
    val font = Font.Builder(context.resources, R.font.figtree).setWeight(weight).setFontVariationSettings("'wght' $weight").build()
    // Letters it doesn't have come from the system.
    return Typeface.CustomFallbackBuilder(FontFamily.Builder(font).build()).setSystemFallback("sans-serif").setStyle(FontStyle(weight, FontStyle.FONT_SLANT_UPRIGHT)).build()
}

@Composable
private fun NoteDetails(note: Note, words: Int?) {
    val colors = LocalStashColors.current
    FlowRow(
        Modifier.padding(top = 9.dp, bottom = 18.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalArrangement = Arrangement.spacedBy(6.dp), itemVerticalAlignment = Alignment.CenterVertically,
    ) {
        note.status?.takeIf { it != NoteStatus.ACTIVE }?.let { ToneBadge(it.label, it.tint, icon = it.icon()) }
        val count = when (words) {
            null -> ""
            1 -> ", 1 word"
            else -> ", $words words"
        }
        BasicText("Edited ${ago(note.updated).lowercase()}$count", style = StashType.small.copy(color = colors.secondary))
        for (tag in note.tags) TagBadge(tag)
    }
}

/** The title, details and text scroll together in the same native view. */
@SuppressLint("ViewConstructor")
class NoteScroll(context: Context, open: OpenNote, look: NoteLook, colors: StashColors, actions: NoteActions, onWriting: (Boolean) -> Unit) : ScrollView(context) {
    val note = NoteView(context, open.editor, look, actions)
    val details = ComposeView(context).apply { isSaveEnabled = false }
    val title = EditText(context)
    private val caret = Rect()
    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    // Android draws the drag handle in another window. When the keyboard
    // scrolls the caret, that window can trail it over the keys. Keep the
    // touch target in place and restore the original handle when motion ends.
    private val handleMotion = object : WindowInsetsAnimation.Callback(DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
        private val ime = WindowInsets.Type.ime()
        private var before = 0
        private var active: WindowInsetsAnimation? = null
        private var restore: (() -> Unit)? = null

        private fun keyboardHeight(): Int {
            val insets = rootWindowInsets ?: return 0
            val keyboard = insets.getInsets(ime).bottom - insets.getInsets(WindowInsets.Type.systemBars()).bottom
            if (keyboard <= 0) return 0
            // Allow for the formatting bar when editing the body.
            return keyboard + if (note.hasFocus()) dp(68) else 0
        }

        override fun onPrepare(animation: WindowInsetsAnimation) {
            if (animation.typeMask and ime != 0) before = keyboardHeight()
        }

        override fun onStart(animation: WindowInsetsAnimation, bounds: WindowInsetsAnimation.Bounds): WindowInsetsAnimation.Bounds {
            if (animation.typeMask and ime == 0) return bounds
            finish()
            val field = findFocus() as? EditText ?: return bounds
            if (field.hasSelection() || field.selectionEnd < 0) return bounds
            val handle = field.textSelectHandle ?: return bounds
            val change = keyboardHeight() - before
            val newBottom = scrollY + height - change
            field.getFocusedRect(caret)
            offsetDescendantRectToMyCoords(field, caret)
            val scrolls = when {
                change > 0 -> caret.bottom + handle.intrinsicHeight > newBottom
                change < 0 -> scrollY > 0 && getChildAt(0).height < newBottom
                else -> false
            }
            if (scrolls) {
                active = animation
                field.setTextSelectHandle(GradientDrawable().apply {
                    setColor(android.graphics.Color.TRANSPARENT)
                    setSize(handle.intrinsicWidth, handle.intrinsicHeight)
                })
                restore = { field.setTextSelectHandle(handle) }
            }
            return bounds
        }

        override fun onProgress(insets: WindowInsets, runningAnimations: List<WindowInsetsAnimation>) = insets

        override fun onEnd(animation: WindowInsetsAnimation) {
            if (active === animation) finish()
        }

        fun finish() {
            restore?.invoke()
            restore = null
            active = null
        }
    }

    init {
        isFillViewport = true
        clipToPadding = false
        setWindowInsetsAnimationCallback(handleMotion)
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
            typeface = figtree(context, 750)
            textSize = 31f
            letterSpacing = -0.03f
            setLineSpacing(0f, 0.95f)
            breakStrategy = LineBreaker.BREAK_STRATEGY_SIMPLE
            setTextColor(look.ink)
            textCursorDrawable?.mutate()?.setTint(look.accent)
            highlightColor = colors.accent.copy(alpha = 0.28f).toArgb()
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
        val initialY = open.scrollY
        setOnScrollChangeListener { _, _, y, _, _ -> open.scrollY = y }
        if (initialY > 0) post { scrollTo(0, initialY) }
        setBackgroundColor(colors.background.toArgb())
        viewTreeObserver.addOnGlobalFocusChangeListener { _, _ -> onWriting(note.hasFocus()) }
        if (open.isNew && !open.isChanged) post {
            val first = if (open.title.isEmpty()) title else note.text
            first.requestFocus()
            context.getSystemService(InputMethodManager::class.java).showSoftInput(first, 0)
        }
    }
    /** Leave room for Android's drag handle above the formatting bar, even on the last line. */
    override fun computeScrollDeltaToGetChildRectOnScreen(rect: Rect): Int {
        // On first focus ScrollView requests the entire note before findFocus() can see
        // the field. Ignore that request. The field requests its actual caret next.
        if (rect.height() > height && rect.height() == note.text.height && rect.width() == note.text.width) return 0
        val handle = (findFocus() as? EditText)?.textSelectHandle?.intrinsicHeight ?: 0
        if (handle <= 0 || height == 0 || rect.height() > height) return super.computeScrollDeltaToGetChildRectOnScreen(rect)
        val target = Rect(rect).apply {
            bottom += handle
            // In landscape the letters and handle take priority over the space above the line.
            top = maxOf(top, bottom - height)
        }
        return super.computeScrollDeltaToGetChildRectOnScreen(target)
    }

    /** Android would show as much of the whole text as fits, and scroll away from the caret for it. */
    override fun onSizeChanged(width: Int, height: Int, oldWidth: Int, oldHeight: Int) {
        val at = scrollY
        // Otherwise ScrollView's own animation for a focused table cell can
        // undo the caret scroll on the next frame.
        val smooth = isSmoothScrollingEnabled
        isSmoothScrollingEnabled = false
        super.onSizeChanged(width, height, oldWidth, oldHeight)
        isSmoothScrollingEnabled = smooth
        scrollTo(0, at)
    }

    /** Use the new field bounds before drawing this frame. Posting the scroll
     * leaves the caret behind the toolbar while the keyboard is moving. */
    override fun onLayout(changed: Boolean, left: Int, top: Int, right: Int, bottom: Int) {
        super.onLayout(changed, left, top, right, bottom)
        if (!changed || height == 0) return
        val field = findFocus() as? EditText ?: return
        if (field.hasSelection()) {
            // A selection can span many screens. Follow its active end.
            field.bringPointIntoView(field.selectionEnd)
        } else if (field.selectionEnd >= 0) {
            field.getFocusedRect(caret)
            field.requestRectangleOnScreen(caret, true)
        }
    }

    /** Compose has already taken focus back from the field by the time the
     * editor leaves. Dismiss its keyboard while the window is still attached. */
    override fun onDetachedFromWindow() {
        handleMotion.finish()
        if (hasWindowFocus()) hideKeyboard()
        super.onDetachedFromWindow()
    }
    fun hideKeyboard() {
        windowInsetsController?.hide(WindowInsets.Type.ime())
    }
}

internal class Format(val label: String, @param:DrawableRes val icon: Int, val isOn: Transaction.() -> Boolean, val toggle: Transaction.() -> Boolean)
private fun mark(label: String, @DrawableRes icon: Int, name: String) = Format(label, icon, { isMarkActive(name) }, { toggleMark(name) })
private fun list(label: String, @DrawableRes icon: Int, kind: ListKind) =
    Format(label, icon, { kind == ListKind.NUMBER && isNumberedHeading || selection.start.let { at -> (0..at.depth).any { at.node(it).listKind == kind } } }, { toggleListKind(kind) })
private val blockFormats = listOf(
    list("Checklist", R.drawable.ic_list_checks, ListKind.TASK),
    list("Bullets", R.drawable.ic_list, ListKind.BULLET),
    list("Numbers", R.drawable.ic_list_ordered, ListKind.NUMBER),
    Format("Quote", R.drawable.ic_quote, { selection.start.let { at -> (0..at.depth).any { at.node(it).type.name == "blockquote" } } }, { toggleQuote() }),
)
internal val formats = listOf(
    Format("Heading", R.drawable.ic_heading_2, { isActive("heading") }, { toggleHeading(2) }),
    *blockFormats.toTypedArray(),
    mark("Bold", R.drawable.ic_bold, "bold"),
    mark("Italic", R.drawable.ic_italic, "italic"),
    mark("Underline", R.drawable.ic_underline, "underline"),
    mark("Strikethrough", R.drawable.ic_strikethrough, "strike"),
    mark("Highlight", R.drawable.ic_highlighter, "highlight"),
)

@Composable
private fun FormatBar(open: OpenNote, page: NoteScroll, compact: Boolean, onTask: () -> Unit,
    onNoteLink: () -> Unit, onLink: () -> Unit, onPicture: () -> Unit) {
    val fill = if (LocalStashColors.current.isDark) Color(0xFF2D2D31) else Color(0xFF0C0C0D)
    // Reading the version makes the bar follow the caret.
    open.version
    Row(
        Modifier.padding(horizontal = 8.dp, vertical = if (compact) 3.dp else 8.dp).fillMaxWidth()
            .shadow(8.dp, RoundedCornerShape(18.dp)).background(fill)
            .padding(horizontal = 4.dp, vertical = if (compact) 2.dp else 4.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val inTable = open.editor.ask { isInTable }
        fun edit(command: Transaction.() -> Boolean) {
            open.editor.closeUndoGroup()
            page.note.perform(command)
            open.editor.closeUndoGroup()
        }
        if (open.editor.state.selection.kind == Selection.Kind.CELLS) {
            CellActions(open, page.note, ::edit)
            return@Row
        }
        Box {
            var inserting by remember { mutableStateOf(false) }
            BarButton(R.drawable.ic_plus, "Insert") { inserting = true }
            if (inserting) Menu({ inserting = false }, keepKeyboard = true) {
                MenuItem("Heading", R.drawable.ic_heading_2) { inserting = false; edit { toggleHeading(2) } }
                MenuItem("Smaller heading", R.drawable.ic_heading_3) { inserting = false; edit { toggleHeading(3) } }
                MenuItem("Text", R.drawable.ic_pilcrow) { inserting = false; edit { !isActive("paragraph") && setBlock("paragraph") } }
                Line()
                for (format in blockFormats) MenuItem(format.label, format.icon, isChosen = open.editor.ask(format.isOn)) {
                    inserting = false
                    edit(format.toggle)
                }
                MenuItem("Code", R.drawable.ic_code, isChosen = open.editor.ask { isActive("codeBlock") }) {
                    inserting = false
                    edit { setBlock(if (isActive("codeBlock")) "paragraph" else "codeBlock") }
                }
                if (!inTable) MenuItem("Table", R.drawable.ic_table) {
                    inserting = false
                    edit { insertTable(rows = 3, columns = 2, headerRow = true) }
                }
                if (!inTable) {
                    if (open.editor.ask { inSection }) MenuItem("Unwrap section", R.drawable.ic_chevrons_down_up) {
                        inserting = false
                        edit { unwrapSection() }
                    } else MenuItem("Collapsible section", R.drawable.ic_chevrons_down_up) {
                        inserting = false
                        edit { insertSection() }
                    }
                }
                MenuItem("Picture", R.drawable.ic_image) { inserting = false; onPicture() }
                if (!inTable) MenuItem("Divider", R.drawable.ic_minus) { inserting = false; edit { insertDivider() } }
                MenuItem("Date and time", R.drawable.ic_clock) {
                    inserting = false
                    edit { insertText(LocalDateTime.now().format(DateTimeFormatter.ofPattern("d MMM yyyy, HH:mm"))); true }
                }
                MenuItem("Task", R.drawable.ic_circle_check) { inserting = false; onTask() }
                MenuItem("Mention a task", R.drawable.ic_tasks) {
                    inserting = false
                    page.note.perform { insertText(if (selection.start.parentOffset > 0) " @" else "@"); true }
                }
                MenuItem("Link to a note", R.drawable.ic_file_text) { inserting = false; onNoteLink() }
            }
        }
        if (inTable) TableMenu(page.note, ::edit)
        Row(Modifier.weight(1f).horizontalScroll(rememberScrollState())) {
            for (format in formats) BarButton(format.icon, format.label, open.editor.ask(format.isOn)) { page.note.perform(format.toggle) }
            BarButton(R.drawable.ic_link, "Link", open.editor.state.linkTarget?.href != null, onClick = onLink)
            BarButton(R.drawable.ic_undo_2, "Undo", isEnabled = open.editor.canUndo) { page.note.undo() }
            BarButton(R.drawable.ic_redo_2, "Redo", isEnabled = open.editor.canRedo) { page.note.redo() }
        }
        BarButton(R.drawable.ic_chevron_down, "Hide keyboard") { page.hideKeyboard() }
    }
}
@Composable
internal fun BarButton(@DrawableRes icon: Int, label: String, isOn: Boolean? = null, isEnabled: Boolean = true, onClick: () -> Unit) = Box(
    // The caret stays in the note.
    Modifier.focusProperties { canFocus = false }.size(44.dp).clip(RoundedCornerShape(13.dp)).background(if (isOn == true) Color(0x2EFFFFFF) else Color.Transparent)
        .clickable(isEnabled, role = Role.Button, onClick = onClick).semantics { contentDescription = label; if (isOn != null) selected = isOn },
    Alignment.Center,
) { Icon(icon, tint = if (isEnabled) Color.White else Color(0x66FFFFFF)) }
