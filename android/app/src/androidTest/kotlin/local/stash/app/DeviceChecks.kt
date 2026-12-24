package local.stash.app

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.graphics.Paint
import android.graphics.Point
import android.graphics.Rect
import android.graphics.pdf.PdfDocument
import android.os.Build
import android.os.Bundle
import android.os.ext.SdkExtensions
import android.util.Log
import android.view.View
import android.view.View.MeasureSpec
import java.io.File
import java.time.Instant
import java.util.concurrent.FutureTask
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import local.stash.document.Node
import local.stash.document.Schema
import local.stash.document.addColumnAndEnter
import local.stash.document.addRowAndEnter
import local.stash.document.deleteTable
import local.stash.document.insertTable
import local.stash.editor.NoteActions
import local.stash.editor.NoteLook
import local.stash.model.Note
import local.stash.model.newId
import local.stash.storage.Storage
import local.stash.storage.TokenStore
import local.stash.storage.initTls
import kotlinx.serialization.json.Json

/**
 * What only a phone or emulator can show. `android/test-device.sh` runs it. It uses folders of its own and
 * leaves the library of the app alone.
 */
class DeviceChecks : Instrumentation() {
    private lateinit var arguments: Bundle
    override fun onCreate(arguments: Bundle) {
        super.onCreate(arguments)
        this.arguments = arguments
        start()
    }
    override fun onStart() {
        val results = Bundle()
        val passed = try {
            val message = when (val check = arguments.getString("check")) {
                "noteScroll" -> checkNoteScroll()
                "pdfText" -> checkPdfText()
                "tokens" -> checkTokens()
                "tls" -> checkTls()
                "save" -> saveUntilKilled()
                "saved" -> checkSaved(arguments.getString("last")!!.toInt())
                else -> error("Unknown check: $check")
            }
            results.putString("result", "PASSED $message")
            true
        } catch (error: Throwable) {
            results.putString("result", "FAILED ${Log.getStackTraceString(error)}")
            false
        }
        finish(if (passed) Activity.RESULT_OK else Activity.RESULT_CANCELED, results)
    }

    /** Use a real text layer to exercise both the Android 14 module and the Android 15 renderer. */
    private fun checkPdfText(): String = runBlocking {
        val extension = SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S)
        val platform = "API ${Build.VERSION.SDK_INT}, S extension $extension"
        val file = File.createTempFile("selection", ".pdf", targetContext.cacheDir)
        try {
            val document = PdfDocument()
            try {
                val paint = Paint().apply { textSize = 18f }
                for ((index, line) in listOf("Spring planting", "Water the ferns").withIndex()) {
                    val page = document.startPage(PdfDocument.PageInfo.Builder(300, 400, index + 1).create())
                    page.canvas.drawText(line, 24f, 72f, paint)
                    document.finishPage(page)
                }
                file.outputStream().use { document.writeTo(it) }
            } finally {
                document.close()
            }
            if (Build.VERSION.SDK_INT == 34 && extension < 13) {
                check(!pdfTextAvailable && file.firstMatch(listOf("ferns")) == null)
                return@runBlocking "PDF text unavailable as expected on $platform"
            }
            check(file.firstMatch(listOf("spring", "ferns")) == 2)
            check(file.selectPdfText(2, null).text == "Water the ferns")
            val quote = file.selectPdfText(2, Point(25, 66) to Point(160, 66))
            check(quote.text == "Water the ferns" && quote.bounds.any { !it.isEmpty }) { "$platform: $quote" }
            "PDF search, page text and drag selection on $platform"
        } finally {
            file.delete()
        }
    }

    /** Exercise Android's focus and scroll requests using a long note without opening the library. */
    private fun checkNoteScroll(): String {
        val task = FutureTask {
            val look = NoteLook(targetContext)
            val note = Note(title = "Garden", content = document("Tend the garden. ".repeat(150)), updated = Instant.EPOCH)
            val page = NoteScroll(targetContext, OpenNote(note, false) {}, look, Appearance().colors(false), NoteActions.None) {}
            page.details.visibility = View.GONE // No Compose window is needed for the metadata.
            fun exact(dp: Int) = MeasureSpec.makeMeasureSpec((dp * look.density).toInt(), MeasureSpec.EXACTLY)
            page.measure(exact(360), exact(340))
            page.layout(0, 0, page.measuredWidth, page.measuredHeight)
            val field = page.note.text
            check(field.height > page.height && field.requestFocus())
            check(page.scrollY == 0) { "Focusing the top of the note hid its title" }

            val handle = checkNotNull(field.textSelectHandle).intrinsicHeight
            val layout = field.layout
            for (line in listOf(layout.lineCount / 2, layout.lineCount - 1)) {
                val caret = Rect(0, layout.getLineTop(line), 2, layout.getLineBottom(line))
                field.requestRectangleOnScreen(Rect(caret), true)
                page.offsetDescendantRectToMyCoords(field, caret)
                check(caret.top >= page.scrollY && caret.bottom + handle <= page.scrollY + page.height) {
                    "The cursor or handle was outside the viewport on line $line"
                }
            }
            // A keyboard animation changes the available height repeatedly.
            // Check each layout before Android can run a later posted scroll.
            field.setSelection(field.length())
            for (height in listOf(310, 260, 180, 125, 165, 270, 340)) {
                page.measure(exact(360), exact(height))
                page.layout(0, 0, page.measuredWidth, page.measuredHeight)
                val cursor = Rect().also(field::getFocusedRect)
                page.offsetDescendantRectToMyCoords(field, cursor)
                check(cursor.top >= page.scrollY && cursor.bottom + handle <= page.scrollY + page.height) {
                    "The last line or handle was clipped during keyboard resize at ${height}dp"
                }
            }
            // Rebuilding the grid should never leave the keyboard without a field.
            val editor = page.note
            editor.perform { insertTable(rows = 2, columns = 2, headerRow = false) }
            check(editor.home() !== field && editor.home()?.isFocused == true) { "The first cell did not get focus" }
            editor.perform { addRowAndEnter() }
            check(editor.home()?.isFocused == true) { "The new row lost focus" }
            editor.perform { addColumnAndEnter(after = true) }
            check(editor.home()?.isFocused == true) { "The new column lost focus" }
            editor.perform { deleteTable() }
            check(field.isFocused) { "The note lost focus when removing the table" }
            "title, last line and handle stayed visible through resizes, and table edits kept focus"
        }
        runOnMainSync(task)
        return task.get()
    }

    private fun checkTokens(): String {
        val tokens = SyncTokens(targetContext)
        val device = "check-${newId()}"
        val other = "check-${newId()}"
        val file = File(targetContext.noBackupFilesDir, "stash.sync.$device.enc")
        val otherFile = File(targetContext.noBackupFilesDir, "stash.sync.$other.enc")
        try {
            val token = "0123456789abcdef".repeat(4)
            tokens.save(device, token)
            check(SyncTokens(targetContext).load(device) == token)
            check(token !in file.readText()) { "The token is readable" }
            tokens.save(device, token.reversed())
            check(tokens.load(device) == token.reversed())
            tokens.save(other, token)
            otherFile.copyTo(file, overwrite = true)
            check(runCatching { tokens.load(device) }.isFailure) { "Took the token of another device" }
            check(runCatching { tokens.save(device, "short") }.isFailure)
            check(runCatching { tokens.load("missing") }.isFailure)
            return "sync API keys are encrypted and only read back for their device"
        } finally {
            file.delete()
            otherFile.delete()
            java.security.KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                .let { keys -> listOf(device, other).forEach { keys.deleteEntry("stash.sync.$it") } }
        }
    }

    /** Signs in with made-up words where nobody runs a Stash server. Only the certificates matter. */
    private fun checkTls(): String {
        initTls(targetContext)
        val folder = File(targetContext.cacheDir, "check-tls")
        folder.deleteRecursively()
        // Use a dummy key with valid syntax so the call reaches certificate verification.
        val type = Class.forName("local.stash.storage.Native")
        val native = type.getField("INSTANCE").get(null)
        val open = type.getMethod("open", String::class.java, TokenStore::class.java)
        val call = type.getMethod("call", Long::class.java, String::class.java, ByteArray::class.java)
        val library = open.invoke(native, folder.path, SyncTokens(targetContext)) as Long
        try {
            fun reply(server: String): String {
                val input = """{"url":"https://$server","apiKey":"${"0".repeat(64)}"}"""
                return (call.invoke(native, library, "configure_sync", input.toByteArray()) as ByteArray).decodeToString()
            }
            val refused = reply("nobody.invalid")
            // Let's Encrypt only offers a list of withdrawn certificates, which Android has to be allowed to fetch.
            val good = listOf("example.com", "badssl.com", "letsencrypt.org").associateWith(::reply)
            check(good.values.none { it == refused }) { "Good certificates were refused: $good" }
            // On a host that was just reached, so these don't fail for being out of reach.
            val bad = listOf("expired.badssl.com", "self-signed.badssl.com", "wrong.host.badssl.com").associateWith(::reply)
            check(bad.values.all { it == refused }) { "Bad certificates were accepted: $bad" }
            return "accepted ${good.keys}, refused ${bad.keys}"
        } finally {
            type.getMethod("close", Long::class.java).invoke(native, library)
            folder.deleteRecursively()
        }
    }

    private val folder get() = File(targetContext.filesDir, "check-save")
    private fun document(text: String): Node = Node.read(
        Json.parseToJsonElement("""{"type":"doc","content":[{"type":"paragraph","content":[{"type":"text","text":"$text"}]}]}"""), Schema.notes,
    )
    /** Counts up in one note, and logs each number once it is saved. */
    private fun saveUntilKilled(): String = runBlocking {
        val storage = Storage.open(folder, SyncTokens(targetContext), CoroutineScope(coroutineContext + SupervisorJob()))
        val library = storage.library
        val id = library.state.notes.firstOrNull()?.id ?: library.addNote("0", null, Instant.now()).id
        var count = library.state.note(id)!!.title.toInt()
        while (true) {
            count++
            library.updateNote(id) { it.copy(title = "$count").withContent(document("$count".repeat(400))) }
            check(storage.save()) { storage.problems.value }
            Log.i("DeviceChecks", "saved $count")
        }
        @Suppress("UNREACHABLE_CODE") ""
    }
    private fun checkSaved(last: Int): String = runBlocking {
        val storage = Storage.open(folder, SyncTokens(targetContext), CoroutineScope(coroutineContext + SupervisorJob()))
        try {
            val note = storage.library.state.notes.single()
            storage.load(note.id)
            check(note.title.toInt() >= last) { "Saved $last but found ${note.title}" }
            check(storage.library.state.note(note.id)!!.content == document(note.title.repeat(400))) { "Title and content don't match" }
            "saved $last, found ${note.title}"
        } finally {
            storage.close()
            if (arguments.getString("cleanup") != null) folder.deleteRecursively()
        }
    }
}
