package local.stash.document

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull

/** An edit or a note that breaks the note format. */
class DocumentError(message: String) : Exception(message)

class NodeType internal constructor(json: JsonElement) {
    val name: String = json["name"].string ?: throw DocumentError("Invalid schema: Unnamed node")
    internal val groups = json["group"].string.orEmpty().split(" ").toSet()
    private val inlineSpec = json["inline"].bool ?: false
    private val atomSpec = json["atom"].bool ?: false
    internal val selectable = json["selectable"].bool ?: true
    val code: Boolean = json["code"].bool ?: false
    internal val defining = json["defining"].bool ?: false
    internal val isolating = json["isolating"].bool ?: false
    internal val preservesNewlines = (json["whitespace"].string ?: if (code) "pre" else "normal") == "pre"
    internal val contentRule = json["content"].string.orEmpty()
    internal val marksRule = json["marks"].string
    internal val defaults = defaultAttributes(json)
    lateinit var schema: Schema internal set
    internal lateinit var contentMatch: ContentMatch
    /** Null when every mark is allowed. */
    internal var markSet: List<MarkType>? = null

    val isText: Boolean = name == "text"
    val isInline: Boolean = inlineSpec || isText
    val isBlock: Boolean get() = !isInline
    val isLeaf: Boolean = contentRule.isEmpty()
    val isAtom: Boolean = isLeaf || atomSpec
    val inlineContent: Boolean get() = contentMatch.inlineContent
    val isTextblock: Boolean get() = isBlock && inlineContent

    /** Missing attributes get their defaults. Unknown ones are kept, so newer data survives a save. */
    internal fun attributes(given: Attrs?): Attrs = if (given.isNullOrEmpty()) defaults else defaults + given
    /** As above, but drops attributes that belong to another node type. */
    internal fun ownAttributes(given: Attrs): Attrs = attributes(given.filterKeys { it in defaults })

    internal fun create(attrs: Attrs? = null, content: Fragment = Fragment.EMPTY, marks: List<Mark> = emptyList()) =
        Node(this, attributes(attrs), content, marks)

    /** Like [create], but adds whatever the content rule still requires. */
    internal fun createAndFill(attrs: Attrs? = null, content: Fragment = Fragment.EMPTY): Node? {
        var filled = content
        if (content.size > 0) filled = (contentMatch.fillBefore(content) ?: return null).append(content)
        val after = contentMatch.matchFragment(filled)?.fillBefore(Fragment.EMPTY, toEnd = true) ?: return null
        return Node(this, attributes(attrs), filled.append(after), emptyList())
    }

    internal fun compatibleContent(other: NodeType) = this === other || contentMatch.compatible(other.contentMatch)
    internal fun validContent(content: Fragment) =
        contentMatch.matchFragment(content)?.validEnd == true && content.children.all { allowsMarks(it.marks) }
    internal fun allowsMark(type: MarkType) = markSet?.contains(type) ?: true
    internal fun allowsMarks(marks: List<Mark>) = marks.all { allowsMark(it.type) }
    internal fun allowedMarks(marks: List<Mark>) = if (markSet == null) marks else marks.filter { allowsMark(it.type) }
}

class MarkType internal constructor(json: JsonElement, internal val rank: Int) {
    val name: String = json["name"].string ?: throw DocumentError("Invalid schema: Unnamed mark")
    internal val inclusive = json["inclusive"].bool ?: true
    private val excludesRule = json["excludes"].string?.split(" ")
    private val defaults = defaultAttributes(json)

    fun create(attrs: Attrs? = null) = Mark(this, if (attrs == null) defaults else defaults + attrs)
    /** Marks exclude their own type unless the schema says otherwise. */
    internal fun excludes(other: MarkType): Boolean {
        val rule = excludesRule ?: return this === other
        return rule == listOf("_") || other.name in rule
    }
}

private fun defaultAttributes(json: JsonElement): Attrs = buildMap {
    for (attribute in json["attrs"].array.orEmpty()) {
        attribute["name"].string?.let { put(it, (attribute["default"] ?: JsonNull).normalized()) }
    }
}

class Schema internal constructor(json: JsonElement) {
    val nodes: Map<String, NodeType>
    val marks: Map<String, MarkType>
    internal val topType: NodeType
    internal val linebreak: NodeType?

    init {
        val types = json["nodes"].array.orEmpty().map(::NodeType)
        nodes = types.associateBy { it.name }
        marks = json["marks"].array.orEmpty().mapIndexed { rank, mark -> MarkType(mark, rank) }.associateBy { it.name }
        val top = nodes[json["top"].string]
        if (top == null || "text" !in nodes || "paragraph" !in nodes) {
            throw DocumentError("Invalid schema: Missing required nodes")
        }
        topType = top
        linebreak = nodes[json["linebreakReplacement"].string]
        for (type in types) {
            type.schema = this
            type.contentMatch = ContentMatch.parse(type.contentRule, types)
        }
        for (type in types) {
            type.markSet = when (val rule = type.marksRule) {
                "_" -> null
                "" -> emptyList()
                null -> if (type.inlineContent) null else emptyList()
                else -> rule.split(" ").mapNotNull { marks[it] }
            }
        }
    }

    internal fun node(name: String) = nodes.getValue(name)
    internal fun mark(name: String) = marks.getValue(name)
    internal fun text(text: String, marks: List<Mark> = emptyList()) = Node(node("text"), text, marks)
    val emptyDocument: Node get() = topType.createAndFill()!!

    companion object {
        /** The format shared with the TipTap editor, generated by `fixtures/editor/schema.fixtures.ts`. */
        val notes: Schema by lazy {
            val file = checkNotNull(Schema::class.java.classLoader!!.getResourceAsStream("stash/schema.json")) {
                "The bundled note format is missing"
            }
            Schema(Json.parseToJsonElement(file.use { it.readBytes().decodeToString() }))
        }
    }
}
