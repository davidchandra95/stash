package local.stash.editortest

import local.stash.editor.*
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.widget.ScrollView
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicText
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import local.stash.document.EditorKey
import local.stash.document.ListKind
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.Transaction
import local.stash.document.addColumn
import local.stash.document.addRow
import local.stash.document.deleteRow
import local.stash.document.insertTable
import local.stash.document.press
import local.stash.document.toggleHeading
import local.stash.document.toggleListKind
import local.stash.document.toggleMark

fun log(text: String) = text.chunked(3500).forEach { Log.i("EditorTest", it) }

class MainActivity : ComponentActivity() {
    var candidate by mutableStateOf("a")
    var size by mutableIntStateOf(1000)
    private var version by mutableIntStateOf(0)
    var noteView: NoteView? = null
    var composeNote: ComposeNote? = null
    /** The view that receives the keyboard for candidate B. */
    var composeRoot: android.view.View? = null
    var scroller: ScrollView? = null
    private var source: Node? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        read(intent)
        setContent { Screen() }
        start(intent)
    }
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.hasExtra("print")) {
            val editor = noteView?.editor ?: composeNote!!.editor
            return log("DONE ${editor.state.selection} ${editor.state.doc.outline().take(1500)}\nproblem ${noteView?.problem() ?: composeNote?.problem()}")
        }
        read(intent)
        start(intent)
    }
    private fun read(intent: Intent) {
        open(intent.getStringExtra("candidate") ?: "a", sample(intent.getIntExtra("size", 1000)))
        size = intent.getIntExtra("size", 1000)
    }
    private fun start(intent: Intent) {
        val mode = intent.getStringExtra("mode") ?: return
        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.decorView.postDelayed({ Checks(this, intent).run(mode) }, 700)
    }
    fun open(candidate: String, doc: Node) {
        noteView = null
        composeNote = null
        source = doc
        this.candidate = candidate
        version++
    }

    private fun command(edit: Transaction.() -> Boolean) {
        noteView?.perform(edit)
        composeNote?.edit { perform(command = edit) }
    }

    @Composable
    private fun Screen() {
        Column(Modifier.fillMaxSize().background(Color.White).windowInsetsPadding(WindowInsets.systemBars.union(WindowInsets.ime))) {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 8.dp)) {
                Button("EditText", candidate == "a") { open("a", sample(size)) }
                Button("Compose", candidate == "b") { open("b", sample(size)) }
                for (option in listOf(1000, 17_000, 150_000)) {
                    Button("${option / 1000}k", size == option) {
                        size = option
                        open(candidate, sample(option))
                    }
                }
            }
            key(version) {
                val doc = source!!
                if (candidate == "a") {
                    AndroidView(
                        { context ->
                            val note = NoteView(context, NoteEditor(doc))
                            noteView = note
                            ScrollView(context).apply {
                                scroller = this
                                isFillViewport = true
                                val side = (20 * resources.displayMetrics.density).toInt()
                                setPadding(side, 0, side, 0)
                                clipToPadding = false
                                addView(note)
                            }
                        },
                        Modifier.weight(1f).clipToBounds(),
                    )
                } else {
                    composeRoot = LocalView.current
                    val note = androidx.compose.runtime.remember { ComposeNote(NoteEditor(doc)).also { composeNote = it } }
                    ComposeNoteField(note, Modifier.weight(1f))
                }
            }
            Row(Modifier.background(Color(FILL)).horizontalScroll(rememberScrollState()).padding(horizontal = 8.dp)) {
                Button("Undo") { noteView?.undo() ?: composeNote?.edit { undo() } }
                Button("Redo") { noteView?.redo() ?: composeNote?.edit { redo() } }
                Button("Bold") { command { toggleMark("bold") } }
                Button("H2") { command { toggleHeading(2) } }
                Button("List") { command { toggleListKind(ListKind.BULLET) } }
                Button("Task") { command { toggleListKind(ListKind.TASK) } }
                Button("In") { command { press(EditorKey.TAB) } }
                Button("Out") { command { press(EditorKey.SHIFT_TAB) } }
                Button("Table") { command { insertTable(2, 3, true) } }
                Button("+Row") { command { addRow(true) } }
                Button("+Column") { command { addColumn(true) } }
                Button("-Row") { command { deleteRow() } }
                Button("Check") { log("problem: ${noteView?.problem() ?: composeNote?.problem()}") }
                Button("Print") { log((noteView?.editor ?: composeNote!!.editor).state.doc.outline().take(3000)) }
            }
        }
    }
    @Composable
    private fun Button(label: String, selected: Boolean = false, click: () -> Unit) = BasicText(
        label, Modifier.focusProperties { canFocus = false }.clickable(onClick = click).padding(horizontal = 10.dp, vertical = 12.dp),
        TextStyle(fontSize = 15.sp, fontWeight = FontWeight.SemiBold, color = Color(if (selected) ACCENT else INK)),
    )
}
