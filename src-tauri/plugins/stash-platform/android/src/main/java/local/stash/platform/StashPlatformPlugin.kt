package local.stash.platform

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.view.WindowManager
import android.view.View
import android.view.inputmethod.InputMethodManager
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsAnimationCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.net.Uri
import android.provider.OpenableColumns
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import android.util.Base64
import android.webkit.WebView
import androidx.activity.result.ActivityResult
import app.tauri.annotation.ActivityCallback
import app.tauri.annotation.Command
import app.tauri.annotation.InvokeArg
import app.tauri.annotation.Permission
import app.tauri.annotation.PermissionCallback
import app.tauri.annotation.TauriPlugin
import app.tauri.plugin.Invoke
import app.tauri.plugin.JSObject
import app.tauri.plugin.Plugin
import java.io.File
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

@InvokeArg class CredentialArgs { lateinit var device: String; var token: String = "" }
@InvokeArg class AppearanceArgs { var dark: Boolean = true; var background: String = "#222620" }
@InvokeArg class UrlArgs { lateinit var url: String }
@InvokeArg class KeyboardArgs { var visible: Boolean = false }

@InvokeArg class ReminderEntryArgs { lateinit var id: String; var title: String = ""; var body: String = ""; var fireAt: Long = 0 }
@InvokeArg class ReminderCancelArgs { var ids: Array<String> = arrayOf() }
@InvokeArg class ReminderSyncArgs { var entries: Array<ReminderEntryArgs> = arrayOf(); var drop: Array<String> = arrayOf() }

@TauriPlugin(permissions = [Permission(strings = [Manifest.permission.POST_NOTIFICATIONS], alias = "notifications")])
class StashPlatformPlugin(private val activity: Activity): Plugin(activity), DefaultLifecycleObserver {
    private external fun initTls(context: Context)
    private var webView: WebView? = null
    override fun load(webView: WebView) {
        this.webView = webView
        initTls(activity.applicationContext)
        (activity as? LifecycleOwner)?.lifecycle?.addObserver(this)
        // Resize the WebView ourselves, including on older Android System WebViews.
        // Zero the consumed insets so newer WebViews do not apply them a second time.
        activity.window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_NOTHING)
        val container = activity.findViewById<View>(android.R.id.content)
        val ime = WindowInsetsCompat.Type.ime()
        val types = WindowInsetsCompat.Type.systemBars() or WindowInsetsCompat.Type.displayCutout() or ime
        fun resize(safe: Insets) {
            container.setPadding(safe.left, safe.top, safe.right, safe.bottom)
        }
        // Insets describe the end of the keyboard animation. Keep the WebView
        // behind the keyboard while it rises and expand it before it falls.
        // Resizing it on every frame makes Chromium drop frames and flash white.
        var moving: WindowInsetsAnimationCompat? = null
        var target = Insets.NONE
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            ViewCompat.setWindowInsetsAnimationCallback(container, object :
                WindowInsetsAnimationCompat.Callback(DISPATCH_MODE_STOP) {
                override fun onPrepare(animation: WindowInsetsAnimationCompat) {
                    if (animation.typeMask and ime != 0) moving = animation
                }
                override fun onProgress(
                    insets: WindowInsetsCompat,
                    runningAnimations: MutableList<WindowInsetsAnimationCompat>,
                ): WindowInsetsCompat {
                    return insets
                }
                override fun onEnd(animation: WindowInsetsAnimationCompat) {
                    if (animation === moving) {
                        moving = null
                        resize(target)
                    }
                }
            })
        }
        ViewCompat.setOnApplyWindowInsetsListener(container) { _, insets ->
            target = insets.getInsets(types)
            val opening = moving != null && target.bottom > container.paddingBottom
            if (!opening) resize(target)
            val keyboard = JSObject().put("visible", insets.isVisible(ime))
            if (opening) keyboard.put("targetHeight", container.height - target.top - target.bottom)
            trigger("keyboard", keyboard)
            WindowInsetsCompat.Builder(insets).setInsets(types, Insets.NONE).build()
        }
        ViewCompat.requestApplyInsets(container)
        activity.intent?.let { takeReminderIntent(it) }
    }
    override fun onNewIntent(intent: Intent) {
        if (takeReminderIntent(intent)) trigger("reminderOpen", JSObject())
    }
    private var reminderTask: String? = null
    private fun takeReminderIntent(intent: Intent): Boolean {
        val task = intent.getStringExtra(Reminders.EXTRA_TASK) ?: return false
        intent.removeExtra(Reminders.EXTRA_TASK)
        reminderTask = task
        return true
    }
    @Command fun reminderStatus(invoke: Invoke) {
        invoke.resolve(JSObject().put("status", Reminders.status(activity)))
    }
    @Command fun reminderRequestPermission(invoke: Invoke) {
        Reminders.markAsked(activity)
        // Before Android 13 there's no runtime permission; notifications start out allowed.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) invoke.resolve()
        else requestPermissionForAlias("notifications", invoke, "reminderPermissionResult")
    }
    @PermissionCallback fun reminderPermissionResult(invoke: Invoke) { invoke.resolve() }
    @Command fun reminderPending(invoke: Invoke) {
        val ids = app.tauri.plugin.JSArray()
        Reminders.pendingIds(activity).forEach { ids.put(it) }
        invoke.resolve(JSObject().put("ids", ids))
    }
    @Command fun reminderSync(invoke: Invoke) {
        try {
            val args = invoke.parseArgs(ReminderSyncArgs::class.java)
            Reminders.sync(activity, args.entries.map { Reminders.Entry(it.id, it.title, it.body, it.fireAt) }, args.drop.toList())
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("Could not schedule reminders") }
    }
    @Command fun reminderCancel(invoke: Invoke) {
        try {
            Reminders.remove(activity, invoke.parseArgs(ReminderCancelArgs::class.java).ids.toList())
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("Could not cancel the snooze") }
    }
    @Command fun reminderTakeOpen(invoke: Invoke) {
        val task = reminderTask
        reminderTask = null
        invoke.resolve(JSObject().put("task", task))
    }
    @Command fun reminderOpenSettings(invoke: Invoke) {
        try {
            activity.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("Could not open notification settings") }
    }
    @Command fun keyboard(invoke: Invoke) {
        val args = invoke.parseArgs(KeyboardArgs::class.java)
        val manager = activity.getSystemService(Context.INPUT_METHOD_SERVICE) as InputMethodManager
        webView?.let { view ->
            if (args.visible) view.post { manager.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT) }
            else manager.hideSoftInputFromWindow(view.windowToken, 0)
        }
        invoke.resolve()
    }
    @Command fun appearance(invoke: Invoke) {
        try {
            val args = invoke.parseArgs(AppearanceArgs::class.java)
            val controller = WindowInsetsControllerCompat(activity.window, activity.window.decorView)
            controller.isAppearanceLightStatusBars = !args.dark
            controller.isAppearanceLightNavigationBars = !args.dark
            // CSS supplies rgb(r, g, b) or a hexadecimal palette color. The production CSS build
            // shortens #ffffff to #fff, which parseColor rejects.
            val numbers = Regex("[0-9]+").findAll(args.background).map { it.value.toInt() }.toList()
            val hex = if (Regex("#[0-9a-fA-F]{3}").matches(args.background)) args.background.replace(Regex("[0-9a-fA-F]")) { it.value.repeat(2) } else args.background
            val color = if (args.background.startsWith("rgb") && numbers.size >= 3) Color.rgb(numbers[0], numbers[1], numbers[2]) else Color.parseColor(hex)
            activity.window.decorView.setBackgroundColor(color)
            webView?.setBackgroundColor(color)
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("Could not update system appearance") }
    }
    override fun onConfigurationChanged(newConfig: Configuration) {
        // Keep the user's current screen and drafts when the device font size changes.
        val zoom = (newConfig.fontScale * 100).toInt()
        webView?.settings?.let { if (it.textZoom != zoom) it.textZoom = zoom }
    }
    override fun onPause(owner: LifecycleOwner) { trigger("lifecycle", JSObject().put("state", "paused")) }
    override fun onResume(owner: LifecycleOwner) {
        // Some WebViews only read prefers-reduced-motion at process start.
        val scale = Settings.Global.getFloat(activity.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f)
        trigger("lifecycle", JSObject().put("state", "resumed").put("reduceMotion", scale == 0f))
    }

    private fun alias(device: String): String {
        require(Regex("[a-zA-Z0-9_-]{1,128}").matches(device))
        return "stash.sync.$device"
    }
    private fun file(device: String) = AtomicFile(File(activity.noBackupFilesDir, "${alias(device)}.enc"))
    private fun key(device: String, create: Boolean): SecretKey {
        val name = alias(device)
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(name, null) as? SecretKey)?.let { return it }
        check(create) { "Missing credential key" }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(name, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256).build())
        }.generateKey()
    }
    @Command fun saveToken(invoke: Invoke) {
        try {
            val args = invoke.parseArgs(CredentialArgs::class.java)
            require(Regex("[a-fA-F0-9]{64}").matches(args.token))
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, key(args.device, true))
            cipher.updateAAD(alias(args.device).toByteArray(Charsets.UTF_8))
            val bytes = cipher.doFinal(args.token.toByteArray(Charsets.UTF_8))
            val encoded = Base64.encodeToString(cipher.iv, Base64.NO_WRAP) + ":" + Base64.encodeToString(bytes, Base64.NO_WRAP)
            val target = file(args.device)
            val stream = target.startWrite()
            try { stream.write(encoded.toByteArray(Charsets.UTF_8)); target.finishWrite(stream) }
            catch (e: Exception) { target.failWrite(stream); throw e }
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("Could not securely save device credentials") }
    }
    @Command fun loadToken(invoke: Invoke) {
        try {
            val args = invoke.parseArgs(CredentialArgs::class.java)
            val pieces = String(file(args.device).readFully(), Charsets.UTF_8).split(":")
            require(pieces.size == 2)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(args.device, false), GCMParameterSpec(128, Base64.decode(pieces[0], Base64.NO_WRAP)))
            cipher.updateAAD(alias(args.device).toByteArray(Charsets.UTF_8))
            val token = String(cipher.doFinal(Base64.decode(pieces[1], Base64.NO_WRAP)), Charsets.UTF_8)
            require(Regex("[a-fA-F0-9]{64}").matches(token))
            invoke.resolve(JSObject().put("token", token))
        } catch (e: Exception) { invoke.reject("Saved credentials are unavailable. Reconnect in Sync settings.") }
    }
    @Command fun background(invoke: Invoke) {
        activity.moveTaskToBack(true)
        invoke.resolve()
    }
    @Command fun pickPdf(invoke: Invoke) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType("application/pdf")
        startActivityForResult(invoke, intent, "pickedPdf")
    }
    @ActivityCallback fun pickedPdf(invoke: Invoke, result: ActivityResult) {
        val uri = result.data?.data
        if (result.resultCode != Activity.RESULT_OK || uri == null) { invoke.resolve(JSObject()); return }
        // Rust reads paths, not content URIs. A large document must not hold up the main thread.
        Thread {
            try {
                val resolver = activity.contentResolver
                val shown = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { row ->
                    if (row.moveToFirst()) row.getString(0) else null
                }
                val name = File(shown ?: "").name.ifBlank { "Document.pdf" }
                val directory = File(activity.cacheDir, "pdf-import")
                directory.deleteRecursively()
                check(directory.mkdirs())
                val target = File(directory, name)
                resolver.openInputStream(uri)!!.use { input -> target.outputStream().use { input.copyTo(it) } }
                invoke.resolve(JSObject().put("path", target.path))
            } catch (e: Exception) { invoke.reject("Could not read that file") }
        }.start()
    }
    @Command fun openUrl(invoke: Invoke) {
        try {
            val args = invoke.parseArgs(UrlArgs::class.java)
            val uri = Uri.parse(args.url)
            require(uri.scheme in listOf("https", "http", "mailto"))
            activity.startActivity(Intent(Intent.ACTION_VIEW, uri))
            invoke.resolve()
        } catch (e: Exception) { invoke.reject("No app could open this link") }
    }
}
