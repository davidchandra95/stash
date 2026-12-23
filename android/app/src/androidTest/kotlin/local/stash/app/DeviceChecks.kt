package local.stash.app

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.os.Bundle
import android.util.Log
import java.io.File
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.runBlocking
import local.stash.document.Node
import local.stash.document.Schema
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
            return "tokens are encrypted, and only read back for their device"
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
        // The app itself only signs in through its own screens.
        val type = Class.forName("local.stash.storage.Native")
        val native = type.getField("INSTANCE").get(null)
        val open = type.getMethod("open", String::class.java, TokenStore::class.java)
        val call = type.getMethod("call", Long::class.java, String::class.java, ByteArray::class.java)
        val library = open.invoke(native, folder.path, SyncTokens(targetContext)) as Long
        try {
            fun reply(server: String): String {
                val input = """{"url":"https://$server","username":"nobody","password":"nothing"}"""
                return (call.invoke(native, library, "sign_in_sync", input.toByteArray()) as ByteArray).decodeToString()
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
