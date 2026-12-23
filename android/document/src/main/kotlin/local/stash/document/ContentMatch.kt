package local.stash.document

import java.util.concurrent.ConcurrentHashMap

/** One state of a node type's content rule, e.g. `paragraph block*`. */
internal class ContentMatch(val validEnd: Boolean) {
    class Edge(val type: NodeType, val next: ContentMatch)
    private class Wrapping(val types: List<NodeType>?)

    val next = mutableListOf<Edge>()
    private val wrapCache = ConcurrentHashMap<NodeType, Wrapping>()

    fun matchType(type: NodeType): ContentMatch? = next.firstOrNull { it.type === type }?.next

    fun matchFragment(fragment: Fragment, start: Int = 0, end: Int = fragment.childCount): ContentMatch? {
        var current: ContentMatch = this
        for (index in start until end) current = current.matchType(fragment.child(index).type) ?: return null
        return current
    }

    val inlineContent get() = next.firstOrNull()?.type?.isInline ?: false
    /** The first node type that can be created here without extra information. */
    val defaultType get() = next.firstOrNull { !it.type.isText }?.type
    val defaultTextblock get() = next.firstOrNull { it.type.isTextblock }?.type

    fun compatible(other: ContentMatch) = next.any { other.matchType(it.type) != null }

    /** Nodes to insert before [after] so that it fits here. */
    fun fillBefore(after: Fragment, toEnd: Boolean = false, startIndex: Int = 0): Fragment? {
        val seen = mutableListOf(this)
        fun search(match: ContentMatch, types: List<NodeType>): Fragment? {
            val finished = match.matchFragment(after, startIndex)
            if (finished != null && (!toEnd || finished.validEnd)) return Fragment.of(types.map { it.createAndFill()!! })
            for (edge in match.next) {
                if (edge.type.isText || edge.next in seen) continue
                seen += edge.next
                search(edge.next, types + edge.type)?.let { return it }
            }
            return null
        }
        return search(this, emptyList())
    }

    /** Node types that would allow [target] to appear here when wrapped around it. */
    fun findWrapping(target: NodeType): List<NodeType>? =
        wrapCache.computeIfAbsent(target) { Wrapping(computeWrapping(it)) }.types

    private fun computeWrapping(target: NodeType): List<NodeType>? {
        val seen = mutableSetOf<NodeType>()
        val active = ArrayDeque(listOf(this to emptyList<NodeType>()))
        while (active.isNotEmpty()) {
            val (match, path) = active.removeFirst()
            if (match.matchType(target) != null) return path
            for (edge in match.next) {
                if (edge.type.isLeaf || edge.type in seen || !(path.isEmpty() || edge.next.validEnd)) continue
                active += edge.type.contentMatch to path + edge.type
                seen += edge.type
            }
        }
        return null
    }

    companion object {
        fun parse(rule: String, types: List<NodeType>): ContentMatch {
            val tokens = Regex("\\w+|[^\\w ]").findAll(rule).map { it.value }.toList()
            return if (tokens.isEmpty()) ContentMatch(true) else dfa(nfa(RuleParser(rule, tokens, types).parse()))
        }

        private fun nfa(expression: Expression): List<List<Arrow>> {
            val states = mutableListOf(mutableListOf<Arrow>())
            fun node(): Int { states += mutableListOf<Arrow>(); return states.size - 1 }
            fun arrow(from: Int, to: Int? = null, term: NodeType? = null) = Arrow(term, to).also { states[from] += it }
            fun connect(arrows: List<Arrow>, to: Int) = arrows.forEach { it.to = to }
            fun compile(expression: Expression, start: Int): List<Arrow> = when (expression) {
                is Expression.Choice -> expression.parts.flatMap { compile(it, start) }
                is Expression.Sequence -> {
                    var from = start
                    for (part in expression.parts.dropLast(1)) {
                        val next = compile(part, from)
                        from = node()
                        connect(next, from)
                    }
                    compile(expression.parts.last(), from)
                }
                is Expression.Star -> {
                    val loop = node()
                    arrow(start, loop)
                    connect(compile(expression.inner, loop), loop)
                    listOf(arrow(loop))
                }
                is Expression.Plus -> {
                    val loop = node()
                    connect(compile(expression.inner, start), loop)
                    connect(compile(expression.inner, loop), loop)
                    listOf(arrow(loop))
                }
                is Expression.Optional -> listOf(arrow(start)) + compile(expression.inner, start)
                is Expression.Name -> listOf(arrow(start, null, expression.type))
            }
            val end = compile(expression, 0)
            connect(end, node())
            return states
        }

        private fun dfa(nfa: List<List<Arrow>>): ContentMatch {
            fun reachable(start: Int): List<Int> {
                val result = mutableListOf<Int>()
                fun scan(node: Int) {
                    val arrows = nfa[node]
                    if (arrows.size == 1 && arrows[0].term == null) return scan(arrows[0].to!!)
                    result += node
                    for (arrow in arrows) if (arrow.term == null && arrow.to!! !in result) scan(arrow.to!!)
                }
                scan(start)
                return result.sortedDescending()
            }
            val labeled = mutableMapOf<List<Int>, ContentMatch>()
            fun explore(states: List<Int>): ContentMatch {
                val out = linkedMapOf<NodeType, MutableList<Int>>()
                for (node in states) for (arrow in nfa[node]) {
                    val targets = out.getOrPut(arrow.term ?: continue) { mutableListOf() }
                    for (target in reachable(arrow.to!!)) if (target !in targets) targets += target
                }
                val state = ContentMatch(nfa.size - 1 in states)
                labeled[states] = state
                for ((type, targets) in out) {
                    val sorted = targets.sortedDescending()
                    state.next += Edge(type, labeled[sorted] ?: explore(sorted))
                }
                return state
            }
            return explore(reachable(0))
        }
    }
}

private class Arrow(val term: NodeType?, var to: Int?)

private sealed interface Expression {
    class Choice(val parts: List<Expression>) : Expression
    class Sequence(val parts: List<Expression>) : Expression
    class Plus(val inner: Expression) : Expression
    class Star(val inner: Expression) : Expression
    class Optional(val inner: Expression) : Expression
    class Name(val type: NodeType) : Expression
}

private class RuleParser(val rule: String, val tokens: List<String>, val types: List<NodeType>) {
    private var position = 0

    fun parse(): Expression {
        val expression = choice()
        if (position != tokens.size) fail(rule)
        return expression
    }
    private fun fail(detail: String): Nothing = throw DocumentError("Invalid schema: $detail")
    private fun eat(token: String) = (tokens.getOrNull(position) == token).also { if (it) position++ }

    private fun choice(): Expression {
        val parts = mutableListOf(sequence())
        while (eat("|")) parts += sequence()
        return parts.singleOrNull() ?: Expression.Choice(parts)
    }
    private fun sequence(): Expression {
        val parts = mutableListOf<Expression>()
        do parts += suffix() while (position < tokens.size && tokens[position] != ")" && tokens[position] != "|")
        return parts.singleOrNull() ?: Expression.Sequence(parts)
    }
    private fun suffix(): Expression {
        var expression = atom()
        while (true) {
            expression = when {
                eat("+") -> Expression.Plus(expression)
                eat("*") -> Expression.Star(expression)
                eat("?") -> Expression.Optional(expression)
                else -> return expression
            }
        }
    }
    private fun atom(): Expression {
        if (eat("(")) return choice().also { if (!eat(")")) fail("Missing ) in $rule") }
        val name = tokens.getOrNull(position++) ?: fail(rule)
        val matches = types.filter { it.name == name }.ifEmpty { types.filter { name in it.groups } }
        if (matches.isEmpty()) fail("No node named $name")
        return matches.singleOrNull()?.let { Expression.Name(it) } ?: Expression.Choice(matches.map { Expression.Name(it) })
    }
}
