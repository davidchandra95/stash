package local.stash.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Point
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.graphics.pdf.PdfRendererPreV
import android.graphics.pdf.models.selection.SelectionBoundary
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.ext.SdkExtensions
import androidx.annotation.ChecksSdkIntAtLeast
import java.io.File
import java.nio.file.Files
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import local.stash.storage.PdfFile
import local.stash.storage.PdfLibrary

/** Keep only the managed copy. The system picker grants access to the selected file alone. */
internal suspend fun PdfLibrary.importFile(context: Context, uri: Uri): PdfFile = withContext(Dispatchers.IO) {
    val resolver = context.contentResolver
    val folder = Files.createTempDirectory(context.cacheDir.toPath(), "pdf-").toFile()
    try {
        val name = resolver.displayName(uri)?.substringAfterLast('/')?.take(128)?.takeIf { it.isNotBlank() && it !in setOf(".", "..") }
        val source = File(folder, name ?: "Document.pdf")
        source.outputStream().use { output -> requireNotNull(resolver.openInputStream(uri)).use { it.copyTo(output) } }
        source.render { require(it.pageCount > 0) }
        add(source)
    } finally {
        folder.deleteRecursively()
    }
}

private inline fun <T> File.render(read: (PdfRenderer) -> T): T =
    ParcelFileDescriptor.open(this, ParcelFileDescriptor.MODE_READ_ONLY).use { PdfRenderer(it).use(read) }

internal suspend fun File.pageCount(): Int = withContext(Dispatchers.IO) { render { it.pageCount } }

/** Only one page may be open on a renderer. Opening, drawing and closing share the same queue. */
private val pdfWorker = Dispatchers.IO.limitedParallelism(1)

internal suspend fun File.showPdf(first: Int, ready: (PdfPages) -> Unit): Nothing = withContext(pdfWorker) {
    render { renderer ->
        val pages = PdfPages(renderer, first)
        withContext(Dispatchers.Main.immediate) {
            ready(pages)
            // Leaving the reader cancels this effect. The renderer then closes on its worker.
            awaitCancellation()
        }
    }
}

internal data class PdfSize(val width: Int, val height: Int) {
    init { require(width > 0 && height > 0) }

    fun heightAt(pixels: Int) = (pixels.toDouble() * height / width).roundToInt().coerceAtLeast(1)

    fun bitmapAt(pixels: Int): PdfSize {
        // Several pages can be on screen. Bound both texture dimensions and bytes per page.
        val scale = min(pixels.toDouble() / width, min(4096.0 / maxOf(width, height), sqrt(2_500_000.0 / width / height)))
        return PdfSize(maxOf(1, (width * scale).roundToInt()), maxOf(1, (height * scale).roundToInt()))
    }
}

internal class PdfPages(private val renderer: PdfRenderer, first: Int) {
    val count = renderer.pageCount
    val initialPage = first.coerceIn(1, count)
    val initialSize = readSize(initialPage)
    val lastSize = if (count == initialPage) initialSize else try {
        readSize(count)
    } catch (_: Exception) {
        initialSize // A damaged last page shouldn't prevent reading the rest of the book.
    }

    private fun readSize(page: Int) = renderer.openPage(page - 1).use { PdfSize(it.width, it.height) }

    suspend fun size(page: Int): PdfSize = withContext(pdfWorker) { readSize(page) }

    suspend fun draw(page: Int, pixels: Int): Bitmap = withContext(pdfWorker) {
        renderer.openPage(page - 1).use { source ->
            val size = PdfSize(source.width, source.height).bitmapAt(pixels)
            val bitmap = Bitmap.createBitmap(size.width, size.height, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(android.graphics.Color.WHITE)
            source.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            bitmap
        }
    }
}

internal data class PdfSelection(val text: String, val bounds: List<RectF>)

// Android 14 can receive text extraction through the PDF system module.
@get:ChecksSdkIntAtLeast(extension = Build.VERSION_CODES.S, api = 13)
internal val pdfTextAvailable get() = Build.VERSION.SDK_INT >= 35 || SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S) >= 13

/** Coordinates are in PDF points. A null range reads the page for native text selection. */
internal suspend fun File.selectPdfText(page: Int, range: Pair<Point, Point>?): PdfSelection = withContext(Dispatchers.IO) {
    if (!pdfTextAvailable) error("PDF text selection is unavailable")
    val first = range?.let { SelectionBoundary(it.first) }
    val last = range?.let { SelectionBoundary(it.second) }
    val parts = if (Build.VERSION.SDK_INT >= 35) {
        render { pdf ->
            pdf.openPage(page - 1).use {
                if (first == null || last == null) it.textContents else it.selectContent(first, last)?.selectedTextContents.orEmpty()
            }
        }
    } else {
        ParcelFileDescriptor.open(this@selectPdfText, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRendererPreV(fd).use { pdf ->
                pdf.openPage(page - 1).use {
                    if (first == null || last == null) it.textContents else it.selectContent(first, last)?.selectedTextContents.orEmpty()
                }
            }
        }
    }
    PdfSelection(parts.joinToString("\n") { it.text }.trim(), parts.flatMap { it.bounds })
}

/** Search one page at a time, keeping only the terms still missing from this book. */
internal suspend fun File.firstMatch(terms: List<String>): Int? = withContext(Dispatchers.IO) {
    if (!pdfTextAvailable) return@withContext null
    val job = currentCoroutineContext()
    val missing = terms.toMutableSet()
    fun matches(text: String): Boolean {
        missing.removeAll { text.contains(it, ignoreCase = true) }
        return missing.isEmpty()
    }
    if (Build.VERSION.SDK_INT >= 35) {
        render { pdf ->
            (0 until pdf.pageCount).firstOrNull { index ->
                job.ensureActive()
                pdf.openPage(index).use { page -> page.textContents.any { matches(it.text) } }
            }?.plus(1)
        }
    } else {
        ParcelFileDescriptor.open(this@firstMatch, ParcelFileDescriptor.MODE_READ_ONLY).use { fd ->
            PdfRendererPreV(fd).use { pdf ->
                (0 until pdf.pageCount).firstOrNull { index ->
                    job.ensureActive()
                    pdf.openPage(index).use { page -> page.textContents.any { matches(it.text) } }
                }?.plus(1)
            }
        }
    }
}
