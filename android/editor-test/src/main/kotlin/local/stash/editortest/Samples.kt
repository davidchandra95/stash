package local.stash.editortest

import local.stash.editor.*
import kotlin.random.Random
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import local.stash.document.Node

/** A made-up note of about [size] characters with every kind of block. */
fun sample(size: Int, tables: Boolean = true, seed: Int = 1): Node {
    if (size == 0) return Node.read(parse("""{"type":"doc","content":[{"type":"paragraph"}]}"""))
    val random = Random(seed)
    val words = ("the garden needs water early in the morning because warm soil keeps roots dry and slow while a small bench " +
        "under the pear tree catches light until late in autumn when we collect seeds and write their names on paper").split(" ")
    fun words(count: Int) = (0 until count).joinToString(" ") { words[random.nextInt(words.size)] }
    fun node(type: String, vararg content: JsonObject, attrs: Map<String, Any> = emptyMap()) = buildJsonObject {
        put("type", JsonPrimitive(type))
        if (attrs.isNotEmpty()) put("attrs", JsonObject(attrs.mapValues { (_, value) -> if (value is Int) JsonPrimitive(value) else if (value is Boolean) JsonPrimitive(value) else JsonPrimitive("$value") }))
        put("content", JsonArray(content.toList()))
    }
    fun text(value: String, vararg marks: String) = buildJsonObject {
        put("type", JsonPrimitive("text"))
        put("text", JsonPrimitive(value))
        if (marks.isNotEmpty()) put("marks", JsonArray(marks.map { buildJsonObject { put("type", JsonPrimitive(it)) } }))
    }
    fun paragraph(count: Int) =
        node("paragraph", text(words(count).replaceFirstChar(Char::uppercase) + " "), text(words(3), listOf("bold", "italic", "highlight", "code").random(random)), text(" " + words(count / 2) + "."))
    fun item(kind: String, vararg more: JsonObject) =
        node("mixedListItem", paragraph(4), *more, attrs = mapOf("kind" to kind) + if (kind == "task") mapOf("checked" to random.nextBoolean()) else emptyMap())
    val blocks = ArrayList<JsonObject>()
    var length = 0
    fun add(block: JsonObject) {
        blocks += block
        length += Node.read(block).textContent.length
    }
    add(node("heading", text("Garden notes"), attrs = mapOf("level" to 1)))
    if (tables) add(paragraph(14))
    if (tables) {
        fun row(type: String) = node("tableRow", *Array(5) { node(type, node("paragraph", text(words(2)))) })
        add(node("table", row("tableHeader"), row("tableCell"), row("tableCell")))
    }
    while (length < size) {
        when (random.nextInt(8)) {
            0 -> add(node("heading", text(words(3).replaceFirstChar(Char::uppercase)), attrs = mapOf("level" to random.nextInt(2, 4))))
            1 -> add(node("mixedList", item("bullet"), item("bullet", node("mixedList", item("number"), item("number"))), item("bullet")))
            2 -> add(node("mixedList", item("task"), item("task"), item("task", node("mixedList", item("task")))))
            3 -> add(node("blockquote", paragraph(8)))
            4 -> add(node("codeBlock", text("fun water(bed: Bed) {\n    bed.soak(12)\n}")))
            else -> add(paragraph(random.nextInt(14, 50)))
        }
    }
    add(node("paragraph", text("The end.")))
    return Node.read(node("doc", *blocks.toTypedArray()))
}
fun parse(text: String) = Json.parseToJsonElement(text)
