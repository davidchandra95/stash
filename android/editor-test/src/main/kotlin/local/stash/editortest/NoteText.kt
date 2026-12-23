package local.stash.editortest

import android.text.Editable
import android.text.SpanWatcher
import android.text.Spannable
import android.text.SpannableStringBuilder
import android.text.TextWatcher

/**
 * Text that does not lay out the rest of the note for every key. When text is inserted, Android tells the
 * layout and the view about each style after it, because its position moved. They measure and draw all those
 * lines again. Their looks have not changed, so neither hears about it here. `androidx.emoji2` does the
 * same for the layout.
 */
class NoteText(text: CharSequence) : SpannableStringBuilder(text) {
    private class Quiet(val watcher: Any) : TextWatcher, SpanWatcher {
        private val text = watcher as TextWatcher
        private val spans = watcher as SpanWatcher
        override fun beforeTextChanged(s: CharSequence?, start: Int, count: Int, after: Int) = text.beforeTextChanged(s, start, count, after)
        override fun onTextChanged(s: CharSequence?, start: Int, before: Int, count: Int) = text.onTextChanged(s, start, before, count)
        override fun afterTextChanged(s: Editable?) = text.afterTextChanged(s)
        override fun onSpanAdded(text: Spannable?, what: Any?, start: Int, end: Int) = spans.onSpanAdded(text, what, start, end)
        override fun onSpanRemoved(text: Spannable?, what: Any?, start: Int, end: Int) = spans.onSpanRemoved(text, what, start, end)
        override fun onSpanChanged(text: Spannable?, what: Any?, ostart: Int, oend: Int, nstart: Int, nend: Int) {
            if (what !is NoteSpan) spans.onSpanChanged(text, what, ostart, oend, nstart, nend)
        }
    }
    private fun isLayout(type: Class<*>?) =
        type?.name == "android.text.DynamicLayout\$ChangeWatcher" || type?.name == "android.widget.TextView\$ChangeWatcher"
    private fun quiet(what: Any?): Any? =
        if (what != null && isLayout(what.javaClass)) super.getSpans(0, length, Quiet::class.java).firstOrNull { it.watcher === what } else what

    override fun setSpan(what: Any?, start: Int, end: Int, flags: Int) =
        super.setSpan(if (what != null && isLayout(what.javaClass)) quiet(what) ?: Quiet(what) else what, start, end, flags)
    override fun removeSpan(what: Any?) {
        super.removeSpan(quiet(what) ?: return)
    }
    override fun getSpanStart(what: Any?) = quiet(what)?.let { super.getSpanStart(it) } ?: -1
    override fun getSpanEnd(what: Any?) = quiet(what)?.let { super.getSpanEnd(it) } ?: -1
    override fun getSpanFlags(what: Any?) = quiet(what)?.let { super.getSpanFlags(it) } ?: 0
    @Suppress("UNCHECKED_CAST")
    override fun <T> getSpans(start: Int, end: Int, type: Class<T>?): Array<T> {
        if (!isLayout(type)) return super.getSpans(start, end, type)
        val found = super.getSpans(start, end, Quiet::class.java).filter { type!!.isInstance(it.watcher) }
        val result = java.lang.reflect.Array.newInstance(type!!, found.size) as Array<T>
        for (index in found.indices) result[index] = found[index].watcher as T
        return result
    }

    object Factory : Editable.Factory() {
        override fun newEditable(source: CharSequence): Editable = source as? NoteText ?: NoteText(source)
    }
}
