package local.stash.editor

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class TextContrastTest {
    @Test fun keepsReadableColorsAndDarkensLightHighlightsBehindLightText() {
        val yellow = 0xffffea80.toInt()
        val white = 0xfff5f5f6.toInt()
        val dark = 0xff111112.toInt()
        assertEquals(yellow, readableTint(yellow, dark))
        val dimmed = readableTint(yellow, white)
        assertTrue((dimmed and 255) < 100)
        assertEquals(dimmed, readableTint(dimmed, white))
        assertEquals(0xff6b5400.toInt(), readableTint(0xff6b5400.toInt(), white))
    }

    @Test fun blackTextCanBeReadOnADarkPageAndWhiteTextOnALightPage() {
        assertTrue((readableTint(0xff000000.toInt(), 0xff111112.toInt()) and 255) >= 124)
        assertTrue((readableTint(0xffffffff.toInt(), 0xffffffff.toInt()) and 255) <= 118)
    }
}
