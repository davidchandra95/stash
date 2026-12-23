package local.stash.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        setContent { StashTheme { StashApp(application as StashApplication) } }
    }
    override fun onPause() {
        super.onPause()
        (application as StashApplication).save()
    }
}
