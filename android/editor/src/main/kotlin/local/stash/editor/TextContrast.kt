package local.stash.editor

import kotlin.math.pow

// Relative luminance of opaque sRGB colors. Look up each of the 256 possible channel values.
private val linear = DoubleArray(256) { channel ->
    val value = channel / 255.0
    if (value <= .04045) value / 12.92 else ((value + .055) / 1.055).pow(2.4)
}

private fun luminance(color: Int) = .2126 * linear[color ushr 16 and 255] +
    .7152 * linear[color ushr 8 and 255] + .0722 * linear[color and 255]

/** Keep the original tint if possible. Otherwise move toward black or white until the ratio reaches 4.5. */
internal fun readableTint(tint: Int, against: Int): Int {
    val fixed = luminance(against) + .05
    val end = if (fixed * fixed > 1.05 * .05) 0 else 255
    var color = tint
    for (step in 1..16) {
        val current = luminance(color) + .05
        if (maxOf(current, fixed) >= 4.5 * minOf(current, fixed)) break
        fun channel(shift: Int) = ((tint ushr shift and 255) * (16 - step) + end * step) / 16
        color = (255 shl 24) or (channel(16) shl 16) or (channel(8) shl 8) or channel(0)
    }
    return color
}
