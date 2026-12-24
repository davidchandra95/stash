package local.stash.app

import android.graphics.Bitmap
import android.graphics.Point
import androidx.compose.foundation.Image
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import local.stash.storage.PdfFile

/** A short landscape page at the top is still the current page, even with a taller one below it. */
internal fun useNextPage(height: Int, offset: Int, viewport: Int): Boolean =
    height > 0 && offset > height / 2 && height - offset < viewport / 3

/** The saved offset is relative to a page, so changing the scale or rotating keeps the same line. */
internal class PdfViewport(
    private val book: PdfFile, private val available: Int, private val gap: Int, initialPage: Int, initialSize: PdfSize,
) {
    var zoom by mutableFloatStateOf(book.zoom.coerceIn(.7f, 2.5f))
        private set
    val pixels get() = (available * zoom).roundToInt().coerceAtLeast(1)
    private val overflow get() = (pixels - available).coerceAtLeast(0)

    val name = book.name
    val list = LazyListState(initialPage - 1, (book.y.coerceIn(0f, 1f) * (initialSize.heightAt(pixels) + gap)).roundToInt())
    var pan by mutableStateOf(ScrollState((book.x.coerceIn(0f, 1f) * overflow).roundToInt()))
        private set
    val page by derivedStateOf {
        val info = list.layoutInfo
        val first = list.firstVisibleItemIndex + 1
        val height = pageHeight
        if (first < info.totalItemsCount && useNextPage(height, list.firstVisibleItemScrollOffset, info.viewportSize.height)) {
            first + 1
        } else first
    }

    private val pageHeight: Int
        get() = list.layoutInfo.visibleItemsInfo.firstOrNull { it.index == list.firstVisibleItemIndex }?.size ?: 0

    fun reading(): PdfFile {
        val height = pageHeight
        return book.copy(
            page = list.firstVisibleItemIndex + 1, zoom = zoom, x = (pan.value.toFloat() / maxOf(1, overflow)).coerceIn(0f, 1f),
            y = if (height > 0) (list.firstVisibleItemScrollOffset.toFloat() / (height + gap)).coerceIn(0f, 1f) else book.y,
        )
    }

    fun resize(scale: Float) {
        val next = scale.coerceIn(.7f, 2.5f)
        if (next == zoom) return
        val before = reading()
        val ratio = next / zoom
        val offset = (list.firstVisibleItemScrollOffset * ratio).roundToInt()
        zoom = next
        pan = ScrollState((before.x * overflow).roundToInt())
        list.requestScrollToItem(before.page - 1, offset)
    }

    fun goTo(number: Int) {
        list.requestScrollToItem(number - 1)
        pan = ScrollState(0)
    }
}

internal data class PdfExcerpt(val page: Int, val selection: PdfSelection)

@Composable
internal fun PdfScroll(
    pages: PdfPages, viewport: PdfViewport, excerpt: PdfExcerpt?, onClear: () -> Unit, select: (Int, Pair<Point, Point>) -> Unit,
) {
    val density = LocalDensity.current
    val width = with(density) { viewport.pixels.toDp() }
    BoxWithConstraints(Modifier.fillMaxSize().background(LocalStashColors.current.fill)) {
        val documentWidth = maxOf(maxWidth, width + 36.dp)
        // This is scroll padding, not part of the last page. A short final page
        // can align at the top, and its saved position has the same scale as the rest.
        val lastHeight = with(density) { pages.lastSize.heightAt(viewport.pixels).toDp() }
        val tail = maxOf(94.dp, maxHeight - lastHeight - 14.dp)
        // A single horizontal pan moves the whole document. Page heights can differ.
        Box(Modifier.fillMaxSize().horizontalScroll(viewport.pan)) {
            LazyColumn(
                Modifier.width(documentWidth).fillMaxHeight(), state = viewport.list,
                contentPadding = PaddingValues(top = 14.dp, bottom = tail), verticalArrangement = Arrangement.spacedBy(14.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                items(pages.count) { index ->
                    val number = index + 1
                    var size by remember(pages, number) {
                        mutableStateOf(if (number == pages.count) pages.lastSize else pages.initialSize)
                    }
                    var image by remember(pages, number) { mutableStateOf<Bitmap?>(null) }
                    var failed by remember(pages, number) { mutableStateOf(false) }
                    val pixels = viewport.pixels
                    LaunchedEffect(pages, number, pixels) {
                        failed = false
                        try {
                            if (image == null && number != pages.initialPage && number != pages.count) size = pages.size(number)
                            image = pages.draw(number, pixels)
                        } catch (e: CancellationException) { throw e }
                        catch (_: Exception) { failed = true }
                    }
                    val height = with(density) { size.heightAt(pixels).toDp() }
                    Box(Modifier.size(width, height).shadow(4.dp, RoundedCornerShape(4.dp))
                        .background(Color.White), Alignment.Center) {
                        val bitmap = image
                        if (bitmap != null) {
                            PdfPaper(number, pages.count, bitmap, size, excerpt?.takeIf { it.page == number }?.selection,
                                onClear, select)
                        } else if (failed) {
                            BasicText("Couldn’t display page $number.", style = StashType.body.copy(color = Color.DarkGray))
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PdfPaper(
    page: Int, total: Int, image: Bitmap, points: PdfSize, selection: PdfSelection?,
    onClear: () -> Unit, onSelect: (Int, Pair<Point, Point>) -> Unit,
) {
    val tint = LocalStashColors.current.accent.copy(alpha = .28f)
    val clear by rememberUpdatedState(onClear)
    val select by rememberUpdatedState(onSelect)
    Image(image.asImageBitmap(), "Page $page of $total",
        Modifier.fillMaxSize().pointerInput(page, points) {
            fun point(at: Offset) = Point(
                (at.x * points.width / size.width).toInt().coerceIn(0, points.width - 1),
                (at.y * points.height / size.height).toInt().coerceIn(0, points.height - 1),
            )
            var start = Offset.Zero
            var end = Offset.Zero
            detectDragGesturesAfterLongPress(
                onDragStart = { clear(); start = it; end = it },
                onDragEnd = { select(page, point(start) to point(end)) },
            ) { change, _ -> change.consume(); end = change.position }
        }.drawWithContent {
            drawContent()
            val sx = size.width / points.width
            val sy = size.height / points.height
            selection?.bounds?.forEach { rect ->
                drawRect(tint, Offset(rect.left * sx, rect.top * sy), Size(rect.width() * sx, rect.height() * sy))
            }
        }, contentScale = ContentScale.FillBounds)
}
