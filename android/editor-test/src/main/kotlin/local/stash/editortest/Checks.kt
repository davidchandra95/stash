package local.stash.editortest

import local.stash.editor.*
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Rect
import android.util.Base64
import android.view.PixelCopy
import java.io.ByteArrayOutputStream
import android.os.Debug
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.FrameMetrics
import android.view.View.MeasureSpec
import android.view.Window
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import java.util.Collections
import kotlin.random.Random
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import local.stash.document.EditorKey
import local.stash.document.HeaderPart
import local.stash.document.ListKind
import local.stash.document.Node
import local.stash.document.NoteEditor
import local.stash.document.Selection
import local.stash.document.Slice
import local.stash.document.Transaction
import local.stash.document.*

private operator fun JsonElement.get(key: String) = (this as? JsonObject)?.get(key)?.takeIf { it != JsonNull }
private val JsonElement.string get() = (this as JsonPrimitive).content
private val JsonElement.int get() = string.toInt()

/** Checks that start from the computer. They talk to the views through the same connection a keyboard uses. */
class Checks(private val activity: MainActivity, private val intent: Intent) {
    private val handler = Handler(Looper.getMainLooper())

    fun run(mode: String) = when (mode) {
        "fixtures" -> fixtures()
        "spreadsheet" -> spreadsheet()
        "richpaste" -> richPaste()
        "random" -> random()
        "typing" -> typing()
        "picture" -> picture()
        "caret" -> caret()
        else -> log("unknown mode $mode")
    }

    /** Android places the drag handle at the bottom of the line. Check both the line metrics and
     * the pixels of the real cursor drawable, including an empty final line and wrapping. */
    private fun caret() {
        val doc = Node.read(parse("""
            {"type":"doc","content":[
                {"type":"heading","attrs":{"level":2},"content":[{"type":"text","text":"This is H2"}]},
                {"type":"paragraph","content":[{"type":"text","text":"This paragraph wraps at the edge of the screen."}]},
                {"type":"paragraph","content":[{"type":"text","text":"Hh"}]},
                {"type":"paragraph"}
            ]}
        """))
        var checked = 0
        for ((body, spacing) in listOf(15f to 1.45f, 17f to 1.6f, 19f to 1.8f)) {
            val look = NoteLook(activity, bodySize = body, lineSpacing = spacing)
            val note = NoteView(activity, NoteEditor(doc), look)
            val width = (192 * look.density).toInt()
            note.measure(MeasureSpec.makeMeasureSpec(width, MeasureSpec.EXACTLY), MeasureSpec.UNSPECIFIED)
            note.layout(0, 0, width, note.measuredHeight)
            val field = note.text
            val layout = field.layout
            val cursor = checkNotNull(field.textCursorDrawable)
            val pixels = Bitmap.createBitmap(cursor.intrinsicWidth, layout.height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(pixels)
            for (line in 0 until layout.lineCount) {
                val top = layout.getLineTop(line)
                val bottom = layout.getLineBottom(line)
                val block = field.projection.indexAtText(layout.getLineStart(line))
                val size = field.projection.blocks[block].style.size * look.textScale
                cursor.setBounds(0, top, pixels.width, bottom)
                cursor.draw(canvas)
                val height = (top until bottom).count { pixels.getPixel(0, it) == look.accent }
                val descent = bottom - layout.getLineBaseline(line)
                if (pixels.getPixel(0, bottom - 1) != look.accent || height.toFloat() !in size..(size * 1.2f) || descent > size * .4f) {
                    return log("DONE caret: FAILED body=$body line=$line height=$height size=$size descent=$descent")
                }
                checked++
            }
        }
        log("DONE caret: passed $checked lines")
    }

    /** Read the actual window. Drawing the view into a bitmap would bypass Android's cached text. */
    private fun picture() {
        val image = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        image.eraseColor(Color.MAGENTA)
        val bytes = ByteArrayOutputStream()
        image.compress(Bitmap.CompressFormat.PNG, 100, bytes)
        val src = "data:image/png;base64," + Base64.encodeToString(bytes.toByteArray(), Base64.NO_WRAP)
        val editor = NoteEditor(sample(0))
        editor.perform { insertImages(listOf(NoteImage(src, "Square"))) }
        activity.open("a", editor.state.doc)
        whenReady {
            handler.postDelayed({
                val view = activity.noteView!!.text
                val location = IntArray(2)
                view.getLocationInWindow(location)
                val x = location[0] + (48 * view.resources.displayMetrics.density).toInt()
                val y = location[1] + view.layout.getLineBaseline(0) - (48 * view.resources.displayMetrics.density).toInt()
                val pixel = Bitmap.createBitmap(1, 1, Bitmap.Config.ARGB_8888)
                PixelCopy.request(activity.window, Rect(x, y, x + 1, y + 1), pixel, { result ->
                    val color = pixel.getPixel(0, 0)
                    if (result == PixelCopy.SUCCESS && color == Color.MAGENTA) log("DONE picture: passed")
                    else log("DONE picture: FAILED copy=$result color=${Integer.toHexString(color)}")
                }, handler)
            }, 1500)
        }
    }

    /** One open note, whichever view shows it. */
    private inner class Target {
        val a = activity.noteView
        val b = activity.composeNote
        val editor: NoteEditor = a?.editor ?: b!!.editor
        val home get() = a?.home()
        private var owner: Any? = null
        private var held: InputConnection? = null
        val connection: InputConnection get() {
            val view = home ?: activity.composeRoot!!
            if (owner !== view) {
                owner = view
                held = checkNotNull(view.onCreateInputConnection(EditorInfo())) { "no keyboard connection" }
            }
            return held!!
        }
        fun command(edit: Transaction.() -> Boolean) = a?.perform(edit) ?: b!!.edit { perform(command = edit) }
        fun key(key: EditorKey) = a?.key(key) ?: b!!.edit { key(key) }
        fun undo() = a?.undo() ?: b!!.edit { undo() }
        fun redo() = a?.redo() ?: b!!.edit { redo() }
        fun focus() = if (a != null) a.text.requestFocus() else b!!.focus.requestFocus()
        fun problem(): String? {
            editor.state.doc.check()
            (a?.problem() ?: b?.problem())?.let { return it }
            val view = home ?: return null
            if (editor.state.selection.kind == Selection.Kind.CELLS) return null
            if (!view.isFocused) return "focus is elsewhere"
            val wanted = view.projection.range(editor.state.selection, view.base)
            val shown = IntRange2(minOf(view.selectionStart, view.selectionEnd), maxOf(view.selectionStart, view.selectionEnd))
            return if (wanted == shown) null else "selection differs: note $wanted ${editor.state.selection}, view $shown"
        }
        val shown get() = home?.let { IntRange2(it.selectionStart, it.selectionEnd) } ?: b!!.state.selection.let { IntRange2(it.min, it.max) }
        val length get() = home?.projection?.length ?: b!!.state.text.length
        /** What the space bar row's Backspace does in Gboard. */
        fun backspace() {
            if (shown.from != shown.to) connection.commitText("", 1) else connection.deleteSurroundingTextInCodePoints(1, 0)
        }
    }

    /** Use only on an isolated emulator. Exercises Android's actual clipboard and cell editors. */
    private fun richPaste() {
        activity.open("a", Schema.notes.emptyDocument)
        whenReady {
            val target = Target()
            target.focus()
            val clipboard = activity.getSystemService(android.content.ClipboardManager::class.java)
            try {
                val html = """<p><b>Mint</b> <a href="https://example.org">guide</a></p><table><tr><th>Seeds</th><td>12</td></tr></table>"""
                clipboard.setPrimaryClip(android.content.ClipData.newHtmlText("Garden", "Mint guide", html))
                target.home!!.onTextContextMenuItem(android.R.id.paste)
                val doc = target.editor.state.doc
                check(doc.child(0).child(0).marks.first().type.name == "bold")
                check(doc.child(0).child(2).marks.first().type.name == "link")
                check(doc.child(1).child(0).child(1).textContent == "12")
                check(target.problem() == null)
                target.undo()
                target.home!!.onTextContextMenuItem(android.R.id.pasteAsPlainText)
                check(target.editor.state.doc.textContent == "Mint guide")
                check(target.editor.state.doc.child(0).child(0).marks.isEmpty())
                check(target.problem() == null)
                log("DONE richpaste: passed")
            } catch (error: Throwable) {
                log("DONE richpaste: FAILED " + error.stackTraceToString().take(1200))
            }
        }
    }

    private fun spreadsheet() {
        activity.open("a", Schema.notes.emptyDocument)
        whenReady {
            val target = Target()
            target.focus()
            val clipboard = activity.getSystemService(android.content.ClipboardManager::class.java)
            fun requireView() {
                val problem = target.problem()
                check(problem == null) { problem.orEmpty() }
            }
            try {
                target.command { insertTable(1, 1, false) }
                val before = target.editor.state.doc
                val text = "Mint\t12\nLily\t18"
                clipboard.setPrimaryClip(android.content.ClipData.newPlainText("Plants", text))
                target.home!!.onTextContextMenuItem(android.R.id.paste)
                requireView()
                val pasted = target.editor.state.doc
                check(pasted.child(0).child(1).child(1).textContent == "18")
                check(target.editor.state.selection.selectedCells.size == 4)
                target.home!!.onTextContextMenuItem(android.R.id.copy)
                check(clipboard.primaryClip?.getItemAt(0)?.text.toString() == text)
                target.undo()
                requireView()
                check(target.editor.state.doc == before)
                target.home!!.onTextContextMenuItem(android.R.id.paste)
                requireView()
                check(target.editor.state.doc == pasted)
                log("DONE spreadsheet: passed")
            } catch (error: Throwable) {
                log("DONE spreadsheet: FAILED " + error.stackTraceToString().take(1200))
            }
        }
    }

    // The recorded edits of the current app

    private fun fixtures() {
        val cases = listOf("edits", "typing", "tables").flatMap { name ->
            activity.assets.open("$name.json").bufferedReader().use { parse(it.readText()) }.jsonArray.mapIndexed { index, case -> "$name $index" to case }
        }
        val only = intent.getStringExtra("only")
        val failures = LinkedHashMap<String, MutableList<String>>()
        var edits = 0
        var typed = 0
        fun next(index: Int) {
            if (index == cases.size) {
                for ((kind, list) in failures) log("${list.size}x $kind\n${list.minBy { it.length }.take(1800)}")
                return log("DONE fixtures: $edits edits, $typed through the keyboard, ${failures.values.sumOf { it.size }} notes differ")
            }
            val (name, case) = cases[index]
            if (only != null && only != name && only != name.substringBefore(" ")) return next2(index, ::next)
            val doc = Node.read(case["doc"]!!)
            activity.open("a", doc)
            whenReady {
                val target = Target()
                target.focus()
                var operation = "open"
                try {
                    for (step in case["steps"]!!.jsonArray) {
                        val select = step["select"]
                        if (select != null) {
                            target.editor.select(selection(select, target.editor.state.doc))
                            continue
                        }
                        operation = step["op"]!!.string
                        val before = target.editor.state
                        target.editor.closeUndoGroup()
                        if (perform(operation, step, target)) typed++
                        edits++
                        val expected = step["doc"]?.let { Node.read(it) } ?: before.doc
                        val state = target.editor.state
                        val problem = when {
                            state.doc != expected -> "document differs\n  before ${before.doc.outline()} ${before.selection}\n  expected ${expected.outline()}\n  actual ${state.doc.outline()}"
                            "${state.selection}" != describe(step["selection"]!!) -> "selection differs from ${describe(step["selection"]!!)}: ${state.selection}\n  before ${before.doc.outline()} ${before.selection}\n  now ${state.doc.outline()}"
                            else -> target.problem()?.let { "view: $it\n before ${before.doc.outline()} ${before.selection}" }
                        }
                        if (problem != null) throw AssertionError(problem)
                    }
                } catch (error: Throwable) {
                    val what = "$error"
                    failures.getOrPut("${operation.take(5)} ${what.lineSequence().first().take(60)}") { ArrayList() } +=
                        "$name $operation $what\n${if (error is AssertionError) "" else error.stackTrace.take(9).joinToString("\n")}"
                }
                next(index + 1)
            }
        }
        next(0)
    }
    private fun next2(index: Int, next: (Int) -> Unit) { handler.post { next(index + 1) } }
    private fun whenReady(then: () -> Unit) {
        handler.post {
            val ready = activity.noteView?.isLaidOut == true || activity.candidate == "b" && activity.composeNote != null
            if (ready) then() else whenReady(then)
        }
    }

    /** Returns whether it went through the keyboard connection. */
    private fun perform(operation: String, step: JsonElement, target: Target): Boolean {
        val editor = target.editor
        val cells = editor.state.selection.kind == Selection.Kind.CELLS
        if (!cells) {
            if (operation.startsWith("key:")) return true.also { target.connection.commitText(operation.drop(4), 1) }
            when (operation) {
                "enter" -> return true.also { target.connection.commitText("\n", 1) }
                "backspace" -> return true.also { target.backspace() }
                "type" -> return true.also { target.connection.commitText("zed", 1) }
                "delete" -> if (target.shown.from == target.shown.to) return true.also { target.connection.deleteSurroundingTextInCodePoints(0, 1) }
            }
        }
        when (operation) {
            "undo" -> target.undo()
            "redo" -> target.redo()
            "backspace" -> target.key(EditorKey.BACKSPACE)
            "delete" -> target.key(EditorKey.DELETE)
            "enter" -> target.key(EditorKey.ENTER)
            "paste" -> { val slice = Slice.read(step["slice"]!!); target.command { paste(slice) } }
            else -> target.command {
                when (operation) {
                    "tab" -> press(EditorKey.TAB)
                    "shiftTab" -> press(EditorKey.SHIFT_TAB)
                    "shiftEnter" -> press(EditorKey.SHIFT_ENTER)
                    "type" -> { insertText("zed"); true }
                    "bullet" -> toggleListKind(ListKind.BULLET)
                    "number" -> toggleListKind(ListKind.NUMBER)
                    "task" -> toggleListKind(ListKind.TASK)
                    "heading1" -> toggleHeading(1)
                    "heading2" -> toggleHeading(2)
                    "paragraph" -> setBlock("paragraph")
                    "quote" -> toggleQuote()
                    "bold", "italic", "code" -> toggleMark(operation)
                    "rowBefore" -> addRow(after = false)
                    "rowAfter" -> addRow(after = true)
                    "columnBefore" -> addColumn(after = false)
                    "columnAfter" -> addColumn(after = true)
                    "deleteRow" -> deleteRow()
                    "deleteColumn" -> deleteColumn()
                    "deleteTable" -> deleteTable()
                    "mergeCells" -> mergeCells()
                    "splitCell" -> splitCell()
                    "headerRow" -> toggleHeader(HeaderPart.ROW)
                    "headerColumn" -> toggleHeader(HeaderPart.COLUMN)
                    "headerCell" -> toggleHeader(HeaderPart.CELL)
                    "cellColor" -> setCellColor("#ddeeff")
                    "insertTable" -> insertTable(rows = 2, columns = 3, headerRow = true)
                    else -> error("Unknown operation $operation")
                }
            }
        }
        return false
    }
    private fun selection(json: JsonElement, doc: Node): Selection {
        if (json["all"] != null) return Selection.all(doc)
        json["anchorCell"]?.let { return Selection.cells(doc, it.int, json["headCell"]!!.int) }
        json["node"]?.let { return Selection.node(doc, it.int) }
        return Selection.text(doc, json["anchor"]!!.int, json["head"]!!.int)
    }
    private fun describe(json: JsonElement) = when {
        json["all"] != null -> "all"
        json["anchorCell"] != null -> "cells ${json["anchorCell"]!!.int}-${json["headCell"]!!.int}"
        json["node"] != null -> "node ${json["node"]!!.int}"
        else -> "${json["anchor"]!!.int}-${json["head"]!!.int}"
    }

    // Made-up typing, the way keyboards do it

    private fun random() {
        val notes = intent.getIntExtra("notes", 40)
        val steps = intent.getIntExtra("steps", 150)
        val first = intent.getIntExtra("seed", 1)
        val candidate = intent.getStringExtra("candidate") ?: "a"
        val failures = LinkedHashMap<String, MutableList<String>>()
        var edits = 0
        fun next(index: Int) {
            if (index == notes) {
                for ((kind, list) in failures) log("${list.size}x $kind\n${list.minBy { it.length }.take(2200)}")
                return log("DONE random $candidate: $edits edits in $notes notes, ${failures.values.sumOf { it.size }} notes differ")
            }
            val random = Random(first + index)
            activity.open(candidate, sample(400, tables = candidate == "a", seed = first + index))
            whenReady {
                val target = Target()
                target.focus()
                handler.postDelayed({
                    val start = target.editor.state.doc
                    val recent = ArrayDeque<String>()
                    try {
                        repeat(steps) {
                            val name = act(random, target)
                            recent += name
                            if (recent.size > 6) recent.removeFirst()
                            edits++
                            target.problem()?.let { throw AssertionError(it) }
                        }
                        val end = target.editor.state.doc
                        var count = 0
                        while (target.editor.canUndo && count < 500) {
                            count++
                            target.undo()
                            target.problem()?.let { throw AssertionError("undo: $it") }
                        }
                        if (count < 200 && target.editor.state.doc != start) throw AssertionError("undo does not reach the start")
                        repeat(count) { target.redo() }
                        if (target.editor.state.doc != end) throw AssertionError("redo does not reach the end")
                        target.problem()?.let { throw AssertionError("redo: $it") }
                    } catch (error: Throwable) {
                        failures.getOrPut("${recent.lastOrNull()?.substringBefore(' ')} ${"$error".lineSequence().first().take(70)}") { ArrayList() } +=
                            "seed ${first + index} after $recent\n$error\n${if (error is AssertionError) "" else error.stackTrace.take(12).joinToString("\n")}"
                    }
                    next(index + 1)
                }, if (candidate == "b") 60 else 0)
            }
        }
        next(0)
    }
    private val words = listOf("teh", "garden", "I", "wonderful", "ok", "naïve", "café")
    private fun act(random: Random, target: Target): String {
        val ic = target.connection
        fun compose(vararg parts: String) = parts.forEach { ic.setComposingText(it, 1) }
        when (random.nextInt(16)) {
            0, 1 -> {
                val word = words.random(random)
                for (length in 1..word.length) ic.setComposingText(word.take(length), 1)
                // Autocorrect replaces the word and adds the space, in one go or in two.
                val fixed = if (word == "teh") "the" else word
                if (random.nextBoolean()) ic.commitText("$fixed ", 1) else {
                    ic.beginBatchEdit()
                    ic.commitText(fixed, 1)
                    ic.commitText(" ", 1)
                    ic.endBatchEdit()
                }
                return "word $word"
            }
            2 -> return "swipe".also { compose("wonder"); ic.setComposingText("wander ", 1); ic.finishComposingText() }
            3 -> return "japanese".also { compose("k", "か", "かn", "かん", "かんj", "かんじ", "漢字"); ic.commitText("漢字", 1) }
            4 -> return "chinese".also { compose("n", "ni", "ni h", "ni hao"); ic.commitText("你好", 1) }
            5 -> return "emoji".also { ic.commitText("👨‍👩‍👧", 1); if (random.nextBoolean()) ic.deleteSurroundingText(8, 0) }
            6 -> return "enter".also { ic.finishComposingText(); ic.commitText("\n", 1) }
            7, 8 -> return "backspace".also { repeat(random.nextInt(1, 6)) { if (target.editor.state.selection.kind != Selection.Kind.CELLS) target.backspace() else target.key(EditorKey.BACKSPACE) } }
            9 -> {
                val shortcut = listOf("- ", "# ", "1. ", "[ ] ", "> ", "**bold**", "`code`", "-> ", "``` ").random(random)
                for (character in shortcut) target.connection.commitText("$character", 1)
                return "shortcut $shortcut"
            }
            10 -> {
                val a = random.nextInt(target.length + 1)
                val b = if (random.nextInt(3) == 0) random.nextInt(target.length + 1) else a
                ic.setSelection(minOf(a, b), maxOf(a, b))
                return "select $a-$b"
            }
            11 -> {
                // Tapping a word and choosing a suggestion.
                val at = target.shown.from
                val from = maxOf(0, at - 3)
                if (ic.getTextBeforeCursor(3, 0)?.any { !it.isLetter() } != false) return "suggestion skipped"
                ic.setComposingRegion(from, at)
                ic.setComposingText("sun", 1)
                ic.commitText("sunny", 1)
                return "suggestion"
            }
            12 -> return "undo".also { target.undo() }
            13 -> return "redo".also { target.redo() }
            14 -> {
                val name = listOf("tab", "shiftTab", "bullet", "task", "number", "heading2", "bold", "quote", "paragraph").random(random)
                perform(name, JsonObject(emptyMap()), target)
                return name
            }
            else -> return "lines".also { ic.commitText("first line\nsecond line", 1) }
        }
    }

    // Speed

    private fun typing() {
        val candidate = intent.getStringExtra("candidate") ?: "a"
        val size = intent.getIntExtra("size", 1000)
        val doc = sample(size)
        val opened = System.nanoTime()
        activity.open(candidate, doc)
        whenReady {
            activity.window.decorView.viewTreeObserver.registerFrameCommitCallback {
                log("open $candidate $size: ${(System.nanoTime() - opened) / 1_000_000} ms")
            }
            activity.window.decorView.invalidate()
            handler.postDelayed({ typeInto(Target().also { it.focus() }, candidate, size) }, 2500)
        }
    }
    private fun typeInto(target: Target, candidate: String, size: Int) {
        val middle = target.length / 2
        target.connection.setSelection(middle, middle)
        val frames = Collections.synchronizedList(ArrayList<Double>())
        val missed = Collections.synchronizedList(ArrayList<Double>())
        val thread = HandlerThread("frames").apply { start() }
        val listener = Window.OnFrameMetricsAvailableListener { _, metrics, _ ->
            val total = metrics.getMetric(FrameMetrics.TOTAL_DURATION) / 1e6
            frames += total
            if (metrics.getMetric(FrameMetrics.TOTAL_DURATION) > metrics.getMetric(FrameMetrics.DEADLINE)) missed += total
        }
        val edits = ArrayList<Double>()
        val text = "water the garden early and keep the soil warm until autumn comes back "
        var typed = 0
        val total = intent.getIntExtra("keys", 210)
        var word = ""
        fun key() {
            if (typed == total) {
                handler.postDelayed({
                    activity.window.removeOnFrameMetricsAvailableListener(listener)
                    thread.quitSafely()
                    Runtime.getRuntime().gc()
                    val memory = Debug.MemoryInfo().also(Debug::getMemoryInfo)
                    fun line(list: List<Double>) = list.sorted().let { s -> if (s.isEmpty()) "none" else "median %.1f, p95 %.1f, max %.1f ms".format(s[s.size / 2], s[s.size * 95 / 100], s.last()) }
                    log("typing $candidate $size: edit ${line(edits)}; frame ${line(frames)}; missed ${missed.size} of ${frames.size} frames; memory ${memory.totalPss / 1024} MB; problem ${target.problem()}")
                    log("DONE typing $candidate $size")
                }, 500)
                return
            }
            val character = text[typed % text.length]
            if (typed == 5 && intent.hasExtra("trace")) Debug.startMethodTracingSampling(java.io.File(activity.filesDir, "typing.trace").path, 64 shl 20, 200)
            if (typed == total - 1 && intent.hasExtra("trace")) Debug.stopMethodTracing()
            val started = System.nanoTime()
            val ic = target.connection
            when {
                typed % 70 == 69 -> { ic.finishComposingText(); ic.commitText("\n", 1); word = "" }
                character == ' ' -> { ic.commitText("$word ", 1); word = "" }
                else -> { word += character; ic.setComposingText(word, 1) }
            }
            edits += (System.nanoTime() - started) / 1e6
            typed++
            handler.postDelayed(::key, 70)
        }
        handler.postDelayed({
            activity.window.addOnFrameMetricsAvailableListener(listener, Handler(thread.looper))
            key()
        }, 1500)
    }
}
