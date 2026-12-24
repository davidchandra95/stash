package local.stash.document

/** The text saved next to a note, which search reads. Blocks are a blank line apart, like in the current app. */
val Node.plainText: String get() = buildString {
    for ((index, block) in content.children.withIndex()) {
        if (index > 0) append("\n\n")
        appendText(block)
    }
}
private fun StringBuilder.appendText(node: Node) {
    if (node.text != null) {
        append(node.text)
        return
    }
    when (node.type.name) {
        "hardBreak" -> append("\n")
        "noteReference", "taskReference" -> append(node.attrs["fallbackTitle"].string.orEmpty())
        "drawing" -> append("[Drawing]")
        else -> for (child in node.content.children) {
            if (child.isBlock) append("\n\n")
            appendText(child)
        }
    }
}
