package local.stash.app

import android.app.Application
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import local.stash.storage.Storage
import local.stash.storage.initTls

/** Holds the library, which stays open for as long as the app runs. */
class StashApplication : Application() {
    sealed interface Opening {
        data object Loading : Opening
        class Ready(val app: AppState) : Opening
        class Failed(val message: String) : Opening
    }

    /** For work that outlives a screen, such as saving. */
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val _opening = MutableStateFlow<Opening>(Opening.Loading)
    val opening: StateFlow<Opening> = _opening

    override fun onCreate() {
        super.onCreate()
        open()
    }
    fun open() {
        _opening.value = Opening.Loading
        scope.launch {
            _opening.value = try {
                withContext(Dispatchers.IO) { initTls(this@StashApplication) }
                // Where the current app keeps it, for when this one takes its place.
                Opening.Ready(AppState(Storage.open(dataDir, SyncTokens(this@StashApplication), scope), scope, getSharedPreferences("view", MODE_PRIVATE)))
            } catch (error: Exception) {
                Opening.Failed(error.message ?: error.toString())
            }
        }
    }
    /** Android can end the app at any time once it is out of sight. */
    fun save() {
        val storage = (opening.value as? Opening.Ready)?.app?.storage ?: return
        scope.launch { storage.save() }
    }
}
