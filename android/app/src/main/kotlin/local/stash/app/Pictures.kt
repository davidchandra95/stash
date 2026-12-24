package local.stash.app

import android.content.ContentResolver
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import android.provider.OpenableColumns
import java.io.ByteArrayOutputStream
import java.io.IOException
import java.nio.ByteBuffer
import java.util.Base64
import kotlin.math.max
import kotlin.math.roundToInt
import local.stash.document.NoteImage

class PictureError(message: String, cause: Throwable? = null) : Exception(message, cause)

/** Formats every Stash app can show. */
private val shared = setOf("image/png", "image/jpeg", "image/gif", "image/webp", "image/avif", "image/bmp")
/** Pictures are part of the note, which is saved and synced as a whole. Larger ones are made smaller first. */
private const val LARGEST_FILE = 1_000_000
private const val LARGEST_MOVING = 10_000_000
private const val LARGEST_SIDE = 2048

/** Reads a picture so that it can be stored in a note. Takes a moment, so not on the main thread. */
fun ContentResolver.readPicture(uri: Uri): NoteImage {
    val name = displayName(uri) ?: "Picture"
    val file = try {
        openInputStream(uri)?.use { it.readBytes() } ?: throw PictureError("“$name” could not be read.")
    } catch (error: IOException) {
        throw PictureError("“$name” could not be read.", error)
    } catch (error: SecurityException) {
        throw PictureError("“$name” could not be read.", error)
    }
    var type = ""
    var isMoving = false
    val bitmap = try {
        ImageDecoder.decodeBitmap(ImageDecoder.createSource(ByteBuffer.wrap(file))) { decoder, info, _ ->
            type = info.mimeType
            isMoving = info.isAnimated
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val side = max(info.size.width, info.size.height)
            if (side > LARGEST_SIDE) {
                val scale = LARGEST_SIDE.toFloat() / side
                decoder.setTargetSize(max(1, (info.size.width * scale).roundToInt()), max(1, (info.size.height * scale).roundToInt()))
            }
        }
    } catch (error: IOException) {
        throw PictureError("“$name” is not a picture that can be opened.", error)
    }
    try {
        if (type in shared && file.size <= if (isMoving) LARGEST_MOVING else LARGEST_FILE) return picture(type, file, name)
        if (isMoving) throw PictureError("“$name” is too large. Moving pictures can have up to 10 MB.")
        val smaller = ByteArrayOutputStream()
        val format = if (bitmap.hasAlpha()) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.JPEG
        if (!bitmap.compress(format, 88, smaller)) throw PictureError("“$name” could not be converted.")
        return picture(if (bitmap.hasAlpha()) "image/webp" else "image/jpeg", smaller.toByteArray(), name)
    } finally {
        bitmap.recycle()
    }
}
private fun picture(type: String, file: ByteArray, name: String) =
    NoteImage("data:$type;base64,${Base64.getEncoder().encodeToString(file)}", name)

internal fun ContentResolver.displayName(uri: Uri): String? = try {
    query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
} catch (_: RuntimeException) {
    // Only a name. Some apps offer pictures without one.
    null
}
