package local.stash.app

import android.graphics.Point
import java.io.File
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.text.BasicText
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.first
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import local.stash.storage.PdfFile

@Composable
internal fun PdfList(app: AppState, header: @Composable () -> Unit) {
    val colors = LocalStashColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var books by remember { mutableStateOf<List<PdfFile>?>(null) }
    var importing by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val shelf = app.storage.pdfs
    LaunchedEffect(Unit) {
        try { books = shelf.list() }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) scope.launch {
            importing = true
            try {
                val pdf = shelf.importFile(context, uri)
                books = shelf.list()
                app.reader = pdf
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { app.say("Couldn’t open this PDF. Check the file and make sure it has no password.") }
            finally { importing = false }
        }
    }
    fun pick() { if (!importing) picker.launch(arrayOf("application/pdf")) }
    LazyColumn(Modifier.fillMaxSize(), state = rememberTabList(), contentPadding = PaddingValues(bottom = 28.dp)) {
        item("notebooks") { header() }
        if (importing || failed || books == null) item("progress") {
            BasicText(when {
                importing -> "Importing PDF…"
                failed -> "Couldn’t read the PDF library."
                else -> "Opening PDFs…"
            }, Modifier.padding(StashSize.pageInset), StashType.message.copy(color = colors.secondary))
        } else {
            items(books.orEmpty(), key = { it.id }) { book ->
                Box(Modifier.padding(horizontal = StashSize.pageInset)) { PdfRow(app, book) }
            }
            item("import") {
                Row(Modifier.fillMaxWidth().clickable { pick() }.heightIn(min = 54.dp).padding(horizontal = StashSize.pageInset),
                    Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
                    Icon(R.drawable.ic_plus)
                    BasicText("Add a PDF", style = StashType.medium.copy(color = colors.ink))
                }
                if (books.isNullOrEmpty()) BasicText("PDFs stay on this device. Their notes can sync.",
                    Modifier.padding(horizontal = StashSize.pageInset), StashType.small.copy(color = colors.secondary))
            }
        }
    }
}

@Composable
internal fun PdfRow(app: AppState, book: PdfFile) {
    val colors = LocalStashColors.current
    val total by produceState<Int?>(null, book.id, book.available) {
        if (book.available) {
            try { value = app.storage.pdfs.source(book).pageCount() }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { /* Opening the book will show the full error. */ }
        }
    }
    Column {
        Row(Modifier.fillMaxWidth().clickable {
            if (book.available) app.reader = book else app.say("Import this file again to read it.")
        }.heightIn(min = StashSize.resultRow), Arrangement.spacedBy(StashSize.rowGap), Alignment.CenterVertically) {
            Box(Modifier.size(StashSize.resultThumb).background(colors.pressed, StashShape.resultIcon),
                Alignment.Center) { Icon(R.drawable.ic_file_type) }
            Column(Modifier.weight(1f)) {
                BasicText(book.name, style = StashType.resultTitle.copy(color = colors.ink), maxLines = 2, overflow = TextOverflow.Ellipsis)
                val detail = when {
                    !book.available -> "File missing"
                    total == null -> "Page ${book.page}"
                    total == 1 -> "1 page"
                    else -> "$total pages"
                }
                BasicText(detail, style = StashType.supporting.copy(color = colors.secondary))
            }
        }
        Line()
    }
}

@Composable
internal fun PdfReader(app: AppState, book: PdfFile) {
    val file = remember(book.id) { app.storage.pdfs.source(book) }
    var document by remember(file) { mutableStateOf<PdfPages?>(null) }
    var failed by remember(file) { mutableStateOf(false) }
    LaunchedEffect(file) {
        try { file.showPdf(book.page) { document = it } }
        catch (e: CancellationException) { throw e }
        catch (_: Exception) { failed = true }
    }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val pages = document
        if (pages == null) {
            Bar(null, onBack = app::goBack) {
                BasicText(book.name, style = StashType.section.copy(color = LocalStashColors.current.ink),
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            BasicText(if (failed) "Couldn’t display this PDF." else "Opening PDF…",
                Modifier.align(Alignment.Center), StashType.body.copy(color = LocalStashColors.current.secondary))
        } else {
            val width = with(LocalDensity.current) { (maxWidth - 36.dp).roundToPx().coerceAtLeast(1) }
            val gap = with(LocalDensity.current) { 14.dp.roundToPx() }
            val viewport = remember(pages, width, gap) { PdfViewport(book, width, gap, pages.initialPage, pages.initialSize) }
            ReaderContent(app, file, pages, viewport)
        }
    }
}

@Composable
private fun ReaderContent(app: AppState, file: File, pages: PdfPages, viewport: PdfViewport) {
    val colors = LocalStashColors.current
    val scope = rememberCoroutineScope()
    var selected by remember { mutableStateOf<PdfExcerpt?>(null) }
    var text by remember { mutableStateOf<PdfExcerpt?>(null) }
    var selecting by remember { mutableStateOf<Job?>(null) }
    var jumping by rememberSaveable { mutableStateOf(false) }
    var destination by rememberSaveable { mutableStateOf<Int?>(null) }
    var opening by remember { mutableStateOf(false) }

    fun save() {
        val position = viewport.reading()
        if (position != app.reader) app.saveReading(position)
    }
    fun back() {
        save()
        app.goBack()
    }
    fun clear() {
        selecting?.cancel()
        selected = null
    }
    fun companion(quote: PdfExcerpt? = null) {
        if (opening) return
        opening = true
        save()
        val position = viewport.reading()
        scope.launch {
            try { app.companion(position, quote?.selection?.text, quote?.page ?: position.page) }
            catch (e: CancellationException) { throw e }
            catch (_: Exception) { app.say("Couldn’t open the note for this PDF.") }
            finally { opening = false }
        }
    }
    fun select(number: Int, range: Pair<Point, Point>?) {
        if (!pdfTextAvailable) return app.say("Text selection needs an Android system update.")
        clear()
        selecting = scope.launch {
            try {
                val found = file.selectPdfText(number, range)
                if (found.text.isBlank()) app.say(if (range == null) "This page has no selectable text." else "Hold and drag across the text.")
                else if (range == null) text = PdfExcerpt(number, found)
                else selected = PdfExcerpt(number, found)
            } catch (e: CancellationException) { throw e }
            catch (_: Exception) { app.say("Couldn’t select text on this page.") }
        }
    }

    BackHandler { if (selected != null) clear() else back() }
    val keyboard = WindowInsets.ime
    val density = LocalDensity.current
    LaunchedEffect(viewport, destination) {
        val target = destination ?: return@LaunchedEffect
        // Let the number keyboard finish resizing the viewport before positioning a short last page.
        snapshotFlow { keyboard.getBottom(density) }.first { it == 0 }
        withFrameNanos { }
        viewport.goTo(target)
        destination = null
    }
    LaunchedEffect(viewport) {
        snapshotFlow { viewport.reading() }.collectLatest {
            delay(180)
            save()
        }
    }
    LaunchedEffect(viewport, selected) {
        val page = selected?.page ?: return@LaunchedEffect
        snapshotFlow { viewport.list.layoutInfo.visibleItemsInfo.none { it.index == page - 1 } }.first { it }
        clear()
    }

    Column(Modifier.fillMaxSize()) {
        Bar(null, onBack = ::back) {
            Column(Modifier.weight(1f).heightIn(min = 48.dp)
                .clickable(role = Role.Button, onClickLabel = "Go to page") { jumping = true },
                verticalArrangement = Arrangement.Center) {
                BasicText(viewport.name, style = StashType.section.copy(color = colors.ink),
                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                BasicText("${viewport.page} / ${pages.count} · ${(viewport.zoom * 100).roundToInt()}%",
                    style = StashType.label.copy(color = colors.secondary), maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            IconButton(R.drawable.ic_minus, "Smaller") { viewport.resize(viewport.zoom - .15f) }
            IconButton(R.drawable.ic_plus, "Larger") { viewport.resize(viewport.zoom + .15f) }
            IconButton(R.drawable.ic_file_text, "Notes for this PDF") { companion() }
        }
        Box(Modifier.fillMaxSize()) {
            PdfScroll(pages, viewport, selected, ::clear, ::select)
            Row(Modifier.align(Alignment.BottomCenter).padding(horizontal = 16.dp).padding(bottom = 22.dp)
                .shadow(10.dp, RoundedCornerShape(14.dp)).background(colors.ink),
                verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f, fill = false).heightIn(min = 48.dp).clickable(role = Role.Button) {
                    val quote = selected
                    if (quote == null) select(viewport.page, null) else companion(quote)
                }.padding(horizontal = 18.dp, vertical = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Icon(R.drawable.ic_quote, 22.dp, colors.background)
                    BasicText("Add selection to note", style = StashType.button.copy(color = colors.background))
                }
                if (selected != null) Box(Modifier.size(48.dp).clickable(role = Role.Button) { clear() }
                    .semantics { contentDescription = "Clear selection" }, Alignment.Center) {
                    Icon(R.drawable.ic_x, 20.dp, colors.background)
                }
            }
        }
    }
    if (jumping) PagePicker(viewport, pages.count, { jumping = false }) { clear(); destination = it }
    text?.let { content ->
        PdfTextSheet(content.selection.text, { text = null }) { quote ->
            text = null
            companion(PdfExcerpt(content.page, PdfSelection(quote, emptyList())))
        }
    }
}

@Composable
private fun PagePicker(viewport: PdfViewport, total: Int, close: () -> Unit, goTo: (Int) -> Unit) {
    var value by rememberSaveable { mutableStateOf("") }
    val number = value.toIntOrNull()?.takeIf { it in 1..total }
    fun go(page: Int?) {
        if (page != null) {
            goTo(page)
            close()
        }
    }
    TaskSheet("Go to page", close, done = { go(number) }, form = true) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Field(value, "1 to $total", Modifier.weight(1f), type = KeyboardType.Number, onDone = { go(number) }) { value = it.take(8) }
            if (number != null) Pill("Go", true) { go(number) }
        }
        MenuItem("Previous page", R.drawable.ic_chevron_left, enabled = viewport.page > 1) { go(viewport.page - 1) }
        MenuItem("Next page", R.drawable.ic_chevron_right, enabled = viewport.page < total) { go(viewport.page + 1) }
        MenuSeparator()
        MenuItem("Fit width", detail = "100%") { viewport.resize(1f); close() }
    }
}

@Composable
private fun PdfTextSheet(content: String, close: () -> Unit, add: (String) -> Unit) {
    TaskSheet("Select text", close) {
        val colors = LocalStashColors.current
        var field by remember(content) { mutableStateOf(TextFieldValue(content)) }
        val range = field.selection
        val quote = content.substring(range.min, range.max).trim()
        BasicTextField(field, { field = it }, Modifier.fillMaxWidth().heightIn(max = 320.dp),
            readOnly = true, textStyle = StashType.body.copy(color = colors.ink))
        if (quote.isEmpty()) BasicText("Touch and hold a word, then drag to select.", style = StashType.small.copy(color = colors.secondary))
        else Pill("Add selection to note", true) { add(quote) }
    }
}
