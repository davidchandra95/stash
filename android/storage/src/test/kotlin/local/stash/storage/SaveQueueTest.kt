package local.stash.storage

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class SaveQueueTest {
    private val saves = ArrayList<String>()
    private var isBroken = false
    private fun job(name: String): Job = {
        saves += name
        delay(5)
        if (isBroken) throw StorageError("Broken")
    }
    private fun test(check: suspend CoroutineScope.(SaveQueue<String>) -> Unit) = runBlocking { check(SaveQueue(this, urgent = "notebooks")) }

    @Test fun savesAtOnceAndOnlyTheLastOfWhatWaits() = test { queue ->
        for (index in 0..4) queue.add("note", job("$index"))
        delay(2)
        assertEquals(listOf("4"), saves)
        for (index in 5..9) queue.add("note", job("$index"))
        assertNull(queue.flush())
        assertEquals(listOf("4", "9"), saves)
        assertEquals(SaveQueue.Status.SAVED, queue.status.value)
    }
    @Test fun repeatsAFailedSaveBeforeNewerOnes() = test { queue ->
        isBroken = true
        queue.add("note", job("old"))
        assertNotNull(queue.flush())
        queue.add("note", job("new"))
        queue.add("task", job("task"))
        queue.add("notebooks", job("notebooks"))
        delay(20)
        assertEquals("Nothing is tried again by itself", listOf("old"), saves)
        assertEquals(SaveQueue.Status.FAILED, queue.status.value)
        isBroken = false
        assertNull(queue.flush())
        assertEquals(listOf("old", "old", "notebooks", "new", "task"), saves)
    }
}
