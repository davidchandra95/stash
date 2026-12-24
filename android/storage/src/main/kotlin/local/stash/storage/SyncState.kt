package local.stash.storage

import java.time.Instant
import kotlinx.serialization.json.JsonElement

/** What there is to say about syncing with the user's own server. */
data class SyncState(
    val isConnected: Boolean = false,
    val isRunning: Boolean = false,
    /** The address of the server. */
    val server: String = "",
    val lastSync: Instant? = null,
    /** Changes made here that the server doesn't have yet. */
    val pending: Int = 0,
    /** What the last sync wants to be known, such as a note that was changed on two devices. */
    val warnings: List<String> = emptyList(),
    /** Why the last sync failed. */
    val problem: String? = null,
    /** Syncs every few minutes. 0 is only by hand. */
    val minutes: Int = 0,
    /** Pause automatic retries after a 401 without changing the user's interval. */
    val needsApiKey: Boolean = false,
)

/** The part of it that is in the library file. */
internal fun syncRecord(record: JsonElement) = SyncState(
    record["configured"].bool, server = record.text("url"), lastSync = record["lastSuccess"].long?.let(Instant::ofEpochMilli),
    pending = record["pending"].long?.toInt() ?: 0, warnings = record["warnings"].strings,
)
