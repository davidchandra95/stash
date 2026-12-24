package local.stash.editor

import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.util.LruCache
import android.util.Size
import java.io.IOException
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Pictures stored inside notes. A size is known at once, so that text never jumps, and the pixels load in the
 * background when a picture comes into view. Only used on the main thread.
 */
internal object Pictures {
    /** Enough for the full width of a phone or a small tablet. */
    private const val LARGEST_SIDE = 1600
    private val sizes = LruCache<String, Size>(300)
    private val pixels = object : LruCache<String, Bitmap>((Runtime.getRuntime().maxMemory() / 4).coerceAtMost(128L shl 20).toInt()) {
        override fun sizeOf(source: String, bitmap: Bitmap) = bitmap.allocationByteCount
    }
    private val unreadable = HashSet<String>()
    private val waiting = HashMap<String, MutableList<() -> Unit>>()
    private val loader = Executors.newFixedThreadPool(2) { Thread(it, "stash-pictures").apply { priority = Thread.MIN_PRIORITY + 2 } }
    private val main = Handler(Looper.getMainLooper())

    private fun encoded(source: String): String? {
        val comma = source.indexOf(',')
        return if (comma > 0 && source.startsWith("data:image/") && source.substring(0, comma).endsWith(";base64")) source.substring(comma + 1) else null
    }
    /** Null when the picture is not stored in the note or cannot be read. */
    fun size(source: String): Size? {
        sizes.get(source)?.let { return it }
        if (source in unreadable) return null
        val text = encoded(source)
        // The size is near the start of the file, so large pictures do not have to be decoded for it.
        val size = text?.let { readSize(it.take(1 shl 18)) ?: if (it.length > 1 shl 18) readSize(it) else null }
        if (size == null) unreadable += source else sizes.put(source, size)
        return size
    }
    private class Enough : RuntimeException(null, null, false, false)
    private fun readSize(text: String): Size? {
        var size: Size? = null
        try {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(Base64.decode(text, Base64.DEFAULT)))) { _, info, _ ->
                size = info.size
                throw Enough()
            }
        } catch (_: Enough) {
        } catch (_: IOException) {
            // Not a picture, or its size is further on.
        } catch (_: IllegalArgumentException) {
            // Not Base64.
        }
        return size?.takeIf { it.width > 0 && it.height > 0 }
    }

    /** The pixels when they are there already. Otherwise [whenLoaded] is called once they are. */
    fun pixels(source: String, whenLoaded: () -> Unit): Bitmap? {
        pixels.get(source)?.let { return it }
        waiting[source]?.let { it += whenLoaded; return null }
        if (source in unreadable) return null
        waiting[source] = mutableListOf(whenLoaded)
        loader.execute {
            val bitmap = try {
                ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(Base64.decode(encoded(source)!!, Base64.DEFAULT)))) { decoder, info, _ ->
                    val side = max(info.size.width, info.size.height)
                    if (side > LARGEST_SIDE) {
                        val scale = LARGEST_SIDE.toFloat() / side
                        decoder.setTargetSize(max(1, (info.size.width * scale).roundToInt()), max(1, (info.size.height * scale).roundToInt()))
                    }
                    // Shows what there is of a damaged picture.
                    decoder.setOnPartialImageListener { true }
                }
            } catch (error: Exception) {
                Log.w("Stash", "A picture could not be shown", error)
                null
            } catch (error: OutOfMemoryError) {
                Log.w("Stash", "A picture was too large to show", error)
                null
            }
            main.post {
                if (bitmap == null) unreadable += source else pixels.put(source, bitmap)
                waiting.remove(source)?.forEach { it() }
            }
        }
        return null
    }
}
