@file:OptIn(ExperimentalFoundationApi::class)

package local.stash.editortest

import local.stash.editor.*
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.ExpandPolicy
import androidx.compose.foundation.text.input.InputTransformation
import androidx.compose.foundation.text.input.TextFieldBuffer
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.ParagraphStyle
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextIndent
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import local.stash.document.Node
import local.stash.document.NoteEditor

/** Candidate B. The same idea on Compose's own text field, which keeps styles in its text since 1.12. */
class ComposeNote(val editor: NoteEditor) : InputTransformation {
    var projection = Projection(editor.state.doc)
        private set
    val state = TextFieldState()
    var onUpdate: (() -> Unit)? = null
    private var composingSince: Long? = null
    val focus = FocusRequester()

    init {
        state.edit { rewrite(null) }
        state.undoState.clearHistory()
    }

    override fun TextFieldBuffer.transformInput() {
        val count = changes.changeCount
        if (count == 0) return
        select(originalSelection)
        var from = Int.MAX_VALUE
        var oldTo = 0
        var newTo = 0
        for (index in 0 until count) {
            from = minOf(from, changes.getOriginalRange(index).min, changes.getRange(index).min)
            oldTo = maxOf(oldTo, changes.getOriginalRange(index).max)
            newTo = maxOf(newTo, changes.getRange(index).max)
        }
        val old = projection.substring(from, oldTo)
        val new = asCharSequence().substring(from, newTo)
        var start = 0
        while (start < minOf(old.length, new.length) && old[start] == new[start]) start++
        var end = 0
        while (end < minOf(old.length, new.length) - start && old[old.length - 1 - end] == new[new.length - 1 - end]) end++
        if (start + end == maxOf(old.length, new.length)) return
        val time = composingSince ?: now()
        composingSince = if (state.composition != null) time else null
        editor.apply(NativeEdit(from + start, from + old.length - end, new.substring(start, new.length - end)), projection, 0, time)
        if (rewrite(IntRange2(from, oldTo))) selection = shownSelection()
        onUpdate?.invoke()
    }
    private fun shownSelection() = projection.range(editor.state.selection, 0).let { TextRange(it.from, it.to) }
    private fun select(range: TextRange) {
        if (shownSelection() == TextRange(range.min, range.max)) return
        editor.select(projection.selection(range.min, range.max, 0)(editor.state.selection))
    }
    /** Runs a command from a button, or undo. */
    fun edit(command: NoteEditor.() -> Unit) {
        select(state.selection)
        composingSince = null
        editor.command()
        state.edit {
            rewrite(null)
            selection = shownSelection()
        }
        onUpdate?.invoke()
    }

    private fun TextFieldBuffer.rewrite(touched: IntRange2?): Boolean {
        val next = Projection(editor.state.doc)
        val isNew = length == 0
        val update = if (isNew) Update(0, 0, 0, next.blocks.size) else update(projection, next, touched)
        projection = next
        val to = length - update.tail
        val wanted = buildString {
            for (index in update.first until update.last) {
                append(next.blocks[index].text)
                if (index < next.blocks.size - 1) append('\n')
            }
        }
        val current = asCharSequence()
        val room = minOf(wanted.length, to - update.from)
        var start = 0
        while (start < room && current[update.from + start] == wanted[start]) start++
        var end = 0
        while (end < room - start && current[to - 1 - end] == wanted[wanted.length - 1 - end]) end++
        val changed = update.from + start < to - end || start + end < wanted.length
        if (changed) replace(update.from + start, to - end, wanted.substring(start, wanted.length - end))
        val area = TextRange(update.from, length - update.tail)
        if (!isNew) {
            for (style in getSpanStyles(area)) if (style.textRange.let { it.min < area.max && it.max > area.min || it.collapsed }) removeStyle(style)
            for (style in getParagraphStyles(area)) if (style.textRange.let { it.min < area.max && it.max > area.min || it.collapsed }) removeStyle(style)
        }
        for (index in update.first until update.last) style(next.blocks[index], index == next.blocks.size - 1)
        return changed
    }
    private fun TextFieldBuffer.style(block: Block, last: Boolean) {
        val style = block.style
        val range = TextRange(block.start, block.end + if (last) 0 else 1)
        if (range.collapsed) return
        addStyle(ParagraphStyle(lineHeight = style.lineHeight.sp, textIndent = TextIndent(style.indent.sp, style.indent.sp)), range, ExpandPolicy.AtEnd)
        addStyle(
            SpanStyle(
                color = Color(if (style.done) SECONDARY else INK), fontSize = style.size.sp,
                fontWeight = if (style.bold) FontWeight.Bold else FontWeight.Normal,
                fontFamily = if (style.kind == "codeBlock") FontFamily.Monospace else FontFamily.SansSerif,
                textDecoration = if (style.done) TextDecoration.LineThrough else null,
            ),
            range, ExpandPolicy.AtEnd,
        )
        for (run in block.runs) addStyle(style(run), TextRange(block.start + run.from, block.start + run.to), ExpandPolicy.InsideOnly)
    }
    private fun style(run: Block.Run): SpanStyle {
        fun has(name: String) = run.marks.any { it.type.name == name }
        return SpanStyle(
            fontWeight = if (has("bold")) FontWeight.Bold else null, fontStyle = if (has("italic")) FontStyle.Italic else null,
            fontFamily = if (has("code")) FontFamily.Monospace else null,
            background = if (has("highlight")) Color(HIGHLIGHT) else if (has("code")) Color(FILL) else Color.Unspecified,
            color = if (has("link")) Color(ACCENT) else Color.Unspecified,
            textDecoration = if (has("strike")) TextDecoration.LineThrough else if (has("underline") || has("link")) TextDecoration.Underline else null,
        )
    }
    fun problem(): String? = if (state.text.toString() == projection.allText()) null else
        "text differs\n  note ${projection.allText().takeLast(300)}\n  view ${state.text.takeLast(300)}"
}

@Composable
fun ComposeNoteField(note: ComposeNote, modifier: Modifier = Modifier) {
    val scroll = rememberScrollState()
    var layout: (() -> TextLayoutResult?)? = null
    BasicTextField(
        note.state,
        modifier.fillMaxSize().padding(horizontal = 20.dp).focusRequester(note.focus).drawBehind {
            val result = layout?.invoke() ?: return@drawBehind
            if (result.layoutInput.text.length != note.projection.length) return@drawBehind
            for (block in note.projection.blocks) {
                val marker = block.style.marker ?: continue
                val line = result.getLineForOffset(block.start)
                val y = (result.getLineTop(line) + result.getLineBottom(line)) / 2 - scroll.value
                if (y < 0 || y > size.height) continue
                val radius = if (marker is Marker.Task) 9.dp else 2.8.dp
                drawCircle(Color(if (marker is Marker.Task && marker.done) ACCENT else INK), radius.toPx(), Offset((block.style.indent - 15).dp.toPx(), y))
            }
        },
        inputTransformation = note, textStyle = TextStyle(fontSize = 17.sp, lineHeight = 27.sp),
        onTextLayout = { layout = it }, scrollState = scroll,
    )
}

fun Node.outline(): String = text ?: "${type.name}(${content.children.joinToString(" ") { it.outline() }})"
