package local.stash.storage

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

internal typealias Job = suspend () -> Unit

/**
 * Saves one thing after another, starting at once because Android can end the app at any time. What changes
 * again while it waits is saved only once. The rules are those of `src/storage/saveQueue.ts`: a save that failed
 * is kept exactly as it was and goes first when saving is tried again. Newer changes wait behind it.
 *
 * Use it from the one thread that [scope] runs on.
 */
internal class SaveQueue<Key>(
    private val scope: CoroutineScope,
    /** Goes before everything else. */
    private val urgent: Key? = null,
) {
    enum class Status { SAVED, SAVING, FAILED }

    private val waiting = LinkedHashMap<Key, Job>()
    private var failed: Job? = null
    private var running: Deferred<Exception?>? = null
    private val _status = MutableStateFlow(Status.SAVED)
    val status: StateFlow<Status> = _status

    /** What was changed and isn't being saved yet. */
    val keys: Set<Key> get() = waiting.keys.toSet()
    /** Replaces what waits under the same key, and moves behind anything it may depend on. */
    fun add(key: Key, job: Job) {
        waiting.remove(key)
        waiting[key] = job
        if (_status.value != Status.FAILED) start()
    }
    /** Forgets what waits under a key. */
    fun remove(key: Key) {
        waiting.remove(key)
    }

    /** Saves everything now, including what failed before. Returns why it stopped, or null once all is saved. */
    suspend fun flush(): Exception? {
        if (running == null && failed == null && waiting.isEmpty()) return null
        return start().await()
    }
    private fun start(): Deferred<Exception?> {
        running?.let { return it }
        _status.value = Status.SAVING
        return scope.async(start = CoroutineStart.LAZY) { drain() }.also {
            running = it
            it.start()
        }
    }
    private suspend fun drain(): Exception? {
        var error: Exception? = null
        while (error == null) {
            val job = next() ?: break
            failed = job
            try {
                job()
                failed = null
            } catch (stopped: CancellationException) {
                throw stopped
            } catch (problem: Exception) {
                error = problem
            }
        }
        running = null
        _status.value = if (error == null) Status.SAVED else Status.FAILED
        return error
    }
    private fun next(): Job? {
        failed?.let { return it }
        val key = urgent?.takeIf { it in waiting } ?: waiting.keys.firstOrNull() ?: return null
        return waiting.remove(key)
    }
}
