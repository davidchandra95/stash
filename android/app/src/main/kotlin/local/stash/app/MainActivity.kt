package local.stash.app

import android.Manifest
import android.content.Intent
import android.os.Bundle
import android.view.WindowInsetsController
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.collectAsState
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {
    private val stash get() = application as StashApplication
    private val permission = registerForActivityResult(ActivityResultContracts.RequestPermission()) {
        stash.scope.launch { ready()?.reminders?.permissionResult() }
    }

    private suspend fun ready() =
        (stash.opening.first { it !is StashApplication.Opening.Loading } as? StashApplication.Opening.Ready)?.app

    private fun refresh() {
        (stash.opening.value as? StashApplication.Opening.Ready)?.app?.reminders?.refresh()
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        follow(intent)
    }

    private fun follow(intent: Intent) {
        if (intent.action != OPEN_REMINDER) return
        val id = intent.data?.lastPathSegment ?: return
        stash.scope.launch {
            ready()?.openReminder(id, intent.data?.authority == "habit")
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) follow(intent)
        val settings = AppearanceSettings(getSharedPreferences("view", MODE_PRIVATE))
        setContent {
            StashTheme(settings) {
                val dark = LocalStashColors.current.isDark
                SideEffect {
                    val lightBars = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS or
                        WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS
                    window.insetsController?.setSystemBarsAppearance(if (dark) 0 else lightBars, lightBars)
                }
                val center = (stash.opening.collectAsState().value as? StashApplication.Opening.Ready)?.app?.reminders
                if (center?.ask == true) LaunchedEffect(center) {
                    center.ask = false
                    permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                }
                StashApp(stash)
            }
        }
    }
    override fun onStart() {
        super.onStart()
        (application as StashApplication).isInUse = true
    }
    override fun onStop() {
        super.onStop()
        (application as StashApplication).isInUse = false
    }
    override fun onPause() {
        super.onPause()
        (application as StashApplication).save()
    }
}
