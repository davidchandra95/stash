package local.stash.app

import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import org.junit.Assert.assertEquals
import org.junit.Test

class HoldMenuTest {
    private val area = IntRect(10, 40, 380, 810)
    private val card = IntRect(18, 88, 372, 290)

    private fun ByPress.position(height: Int) =
        calculatePosition(card, IntSize(390, 844), LayoutDirection.Ltr, IntSize(240, height))

    @Test fun centersOnTheFingerInsteadOfTheRow() {
        assertEquals(IntOffset(30, 110), ByPress(IntOffset(150, 100), area, 10).position(210))
        assertEquals(IntOffset(110, 230), ByPress(IntOffset(230, 220), area, 10).position(210))
    }

    @Test fun staysWithinTheSafeAreaAtEitherEdge() {
        assertEquals(IntOffset(10, 60), ByPress(IntOffset(12, 50), area, 10).position(300))
        assertEquals(IntOffset(140, 490), ByPress(IntOffset(378, 800), area, 10).position(300))
    }

    @Test fun scrollsOnTheLargerSideOfAShortScreen() {
        val short = IntRect(28, 30, 814, 350)
        val below = ByPress(IntOffset(310, 150), short, 10)
        assertEquals(190, below.maxHeight)
        assertEquals(IntOffset(190, 160), below.position(below.maxHeight))
        val above = ByPress(IntOffset(310, 210), short, 10)
        assertEquals(170, above.maxHeight)
        assertEquals(IntOffset(190, 30), above.position(above.maxHeight))
    }
}
