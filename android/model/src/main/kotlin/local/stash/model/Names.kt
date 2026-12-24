package local.stash.model

import java.math.BigInteger
import java.text.Collator

/** Sorts names the way people expect: "Note 2" before "Note 10", and "é" next to "e". */
class NameOrder : Comparator<String> {
    private val collator = Collator.getInstance()

    override fun compare(a: String, b: String): Int {
        val first = parts(a)
        val second = parts(b)
        for (index in 0 until minOf(first.size, second.size)) {
            // Text and numbers take turns, starting with text.
            val order = if (index % 2 == 0) {
                collator.compare(first[index], second[index])
            } else {
                BigInteger(first[index]).compareTo(BigInteger(second[index]))
            }
            if (order != 0) return order
        }
        return first.size - second.size
    }

    private fun parts(name: String): List<String> {
        val result = ArrayList<String>()
        var end = 0
        for (number in numbers.findAll(name)) {
            result += name.substring(end, number.range.first)
            result += number.value
            end = number.range.last + 1
        }
        return result + name.substring(end)
    }
    private companion object {
        val numbers = Regex("[0-9]+")
    }
}
