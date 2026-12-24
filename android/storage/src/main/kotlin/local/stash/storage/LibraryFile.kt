package local.stash.storage

import java.io.Closeable
import java.io.File
import java.util.concurrent.Executors
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.ExecutorCoroutineDispatcher
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import local.stash.document.Node

/** Why the library didn't do what was asked. */
class StorageError(private val reply: String, val code: String? = null) : Exception(reply) {
    /** The file itself failed, for example on a full disk. Otherwise this one record was refused. */
    val isFile: Boolean get() = reply.startsWith("Storage error")
    /** The record was changed somewhere else in the meantime. */
    val isConflict: Boolean get() = reply.startsWith(CONFLICT)
    /** In words for the person using it, without the marks the library puts in front for programs. */
    override val message: String get() = reply.removePrefix("Storage error: ").removePrefix(CONFLICT).trim()

    private companion object {
        const val CONFLICT = "REVISION_CONFLICT:"
    }
}

/** Keeps the sync API keys, including previously issued device tokens. Called from any thread, and both may throw. */
interface TokenStore {
    fun save(device: String, token: String)
    fun load(device: String): String
}

/** Only on Android, with the app's context, once before the first connection to a server. */
fun initTls(context: Any) = Native.initTls(context)

/** The shared Rust storage, see `crates/stash-jni`. Its functions can't be internal, which changes their names. */
internal object Native {
    init {
        System.loadLibrary("stash_jni")
    }
    external fun open(folder: String, tokens: TokenStore): Long
    /** Returns `{"ok": …}` or `{"error": "…"}` as UTF-8. */
    external fun call(library: Long, name: String, input: ByteArray): ByteArray
    external fun close(library: Long)
    external fun initTls(context: Any)
}

/** A library folder, used away from the main thread. Only one app at a time can have it open. */
class LibraryFile(val folder: File, tokens: TokenStore) : Closeable {
    private val files = worker("stash-library")
    /** For calls that wait for a server, so that saving goes on meanwhile. */
    private val network = worker("stash-sync")
    /** 0 once closed. */
    @Volatile private var library = Native.open(folder.path, tokens)

    private fun worker(name: String): ExecutorCoroutineDispatcher =
        Executors.newSingleThreadExecutor { Thread(it, name).apply { isDaemon = true } }.asCoroutineDispatcher()

    /** Runs one call. [input] is made on the same background thread as [read] reads the reply. */
    internal suspend fun <T> call(
        name: String, usesNetwork: Boolean = false, input: () -> JsonElement? = { null }, read: (JsonElement) -> T,
    ): T {
        val worker: CoroutineDispatcher = if (usesNetwork) network else files
        return withContext(worker) {
            check(library != 0L) { "The library is closed" }
            val reply = Native.call(library, name, input()?.toString()?.toByteArray() ?: ByteArray(0))
            val envelope = Json.parseToJsonElement(reply.decodeToString()) as JsonObject
            read(envelope["ok"] ?: throw StorageError(envelope["error"].string ?: "Storage error: No reply.", envelope["code"].string))
        }
    }
    internal suspend fun call(name: String, input: JsonElement? = null): JsonElement = call(name, input = { input }) { it }

    /** A note's content, checked against the note format. */
    suspend fun content(id: String): Node =
        call("note", input = { jsonOf("id" to id) }) { Node.read(it["content"] ?: throw StorageError("Storage error: The note has no content.")) }

    /** Waits for the calls that are running. */
    override fun close() = runBlocking {
        withContext(network) {
            withContext(files) {
                if (library != 0L) Native.close(library)
                library = 0
            }
        }
        network.close()
        files.close()
    }
}
