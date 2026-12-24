package local.stash.document

import kotlinx.serialization.json.JsonPrimitive
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import org.jsoup.nodes.TextNode

/** Parse only supported note content. Never fetch a URL or execute clipboard markup. */
fun htmlSlice(html: String): Slice? {
    if (html.length > 1_000_000) return null
    val body = Jsoup.parseBodyFragment(html).body()
    body.select("script, style, noscript, iframe, object, [hidden]").remove()
    val blocks = HtmlReader().blocks(body, 0)
    if (blocks.isEmpty()) return null
    blocks.forEach { it.check() }
    val first = if (blocks.first().type.name == "paragraph") 1 else 0
    val last = if (blocks.last().type.name == "paragraph") 1 else 0
    return Slice(Fragment.of(blocks), first, last)
}

private class HtmlReader {
    private val schema = Schema.notes
    private val spaces = Regex("[ \\t\\r\\n]+")
    private val heading = Regex("h[1-6]")
    private val inlineImage = Regex("data:image/(png|webp|jpeg|gif|bmp|avif);base64,[a-zA-Z0-9+/=]+", RegexOption.IGNORE_CASE)
    private fun block(name: String, children: List<Node>, attrs: Attrs? = null) =
        schema.node(name).create(attrs, Fragment.of(children))

    private fun style(el: Element, inherited: List<Mark>): List<Mark> {
        var marks = inherited
        fun add(name: String, attrs: Attrs? = null) { marks = schema.mark(name).create(attrs).addToSet(marks) }
        when (el.normalName()) {
            "strong", "b" -> add("bold")
            "i", "em" -> add("italic")
            "u" -> add("underline")
            "s", "del", "strike" -> add("strike")
            "sub" -> add("subscript")
            "sup" -> add("superscript")
            "mark" -> add("highlight")
            "code" -> add("code")
            "a" -> linkAddress(el.attr("href"))?.let { add("link", mapOf("href" to JsonPrimitive(it))) }
        }
        for (part in el.attr("style").lowercase().split(';')) {
            val value = part.substringAfter(':').trim()
            when (part.substringBefore(':').trim()) {
                "font-weight" -> if (value == "bold" || (value.toIntOrNull() ?: 0) >= 600) add("bold")
                "font-style" -> if (value == "italic") add("italic")
                "text-decoration", "text-decoration-line" -> {
                    if ("underline" in value) add("underline")
                    if ("line-through" in value) add("strike")
                }
            }
        }
        return marks
    }

    fun blocks(parent: Element, depth: Int, inherited: List<Mark> = emptyList()): List<Node> {
        require(depth < 48)
        val result = mutableListOf<Node>()
        val line = mutableListOf<Node>()
        fun flush() {
            if (line.isNotEmpty()) result.add(block("paragraph", line))
            line.clear()
        }
        fun visit(child: org.jsoup.nodes.Node, marks: List<Mark>, level: Int) {
            require(level < 48)
            if (child is TextNode) {
                val text = child.wholeText.replace(spaces, " ")
                if (text.isNotEmpty() && (line.isNotEmpty() || text != " ")) line += schema.text(text, marks)
                return
            }
            if (child !is Element) return
            val tag = child.normalName()
            val next = style(child, marks)
            if (child.isBlock) flush()
            when {
                tag == "br" -> line += schema.node("hardBreak").create()
                tag == "hr" -> result += schema.node("horizontalRule").create()
                tag == "img" -> {
                    val src = child.attr("src")
                    val alt = child.attr("alt")
                    if (inlineImage.matches(src)) line += schema.node("image").create(mapOf(
                        "src" to JsonPrimitive(src), "alt" to JsonPrimitive(alt), "width" to JsonPrimitive(360)))
                    else if (alt.isNotBlank()) line += schema.text(alt, marks)
                }
                tag == "pre" -> result += block("codeBlock", listOfNotNull(child.wholeText().takeIf { it.isNotEmpty() }?.let { schema.text(it) }))
                tag == "blockquote" -> blocks(child, level + 1, next).takeIf { it.isNotEmpty() }?.let { result += block("blockquote", it) }
                heading.matches(tag) -> {
                    child.childNodes().forEach { visit(it, next, level + 1) }
                    result += block("heading", line, mapOf("level" to JsonPrimitive(tag.last().digitToInt())))
                    line.clear()
                }
                tag == "ul" || tag == "ol" -> {
                    val kind = if (tag == "ol") ListKind.NUMBER else ListKind.BULLET
                    val items = child.children().filter { it.normalName() == "li" }.map { li ->
                        val parts = blocks(li, level + 1, next).toMutableList()
                        if (parts.firstOrNull()?.type?.name != "paragraph") parts.add(0, schema.node("paragraph").create())
                        block("mixedListItem", parts, kind.attrs)
                    }
                    if (items.isNotEmpty()) result += block("mixedList", items, mapOf("start" to JsonPrimitive(
                        child.attr("start").toIntOrNull()?.takeIf { it in 1..999999999 } ?: 1)))
                }
                tag == "table" -> {
                    val rows = child.select("tr").filter { it.closest("table") === child }.mapNotNull { row ->
                        val cells = row.children().filter { it.normalName() in setOf("td", "th") }.map { cell ->
                            val parts = blocks(cell, level + 1, next).ifEmpty { listOf(schema.node("paragraph").create()) }
                            block(if (cell.normalName() == "th") "tableHeader" else "tableCell", parts)
                        }
                        if (cells.isEmpty()) null else block("tableRow", cells)
                    }
                    require(rows.size.toLong() * (rows.maxOfOrNull { it.childCount } ?: 0) <= 10000)
                    if (rows.isNotEmpty()) result += block("table", rows)
                }
                else -> child.childNodes().forEach { visit(it, next, level + 1) }
            }
            if (child.isBlock) flush()
        }
        parent.childNodes().forEach { visit(it, inherited, depth) }
        flush()
        return result
    }
}
