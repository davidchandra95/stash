package local.stash.app

import org.junit.Assert.assertEquals
import org.junit.Test

class KeyboardTest {
    @Test fun tabsStayInPlaceUnderTheKeyboardThroughReversals() {
        val travel = listOf(0, 20, 63, 64, 280, 64, 63, 20, 0)
        assertEquals(
            List(travel.size) { 0 },
            travel.map { KeyboardMotion(visible = true, from = 280, to = 0).tabBarInset(height = 64, keyboard = it) },
        )
        assertEquals(0, KeyboardMotion(visible = true, from = 0, to = 280).tabBarInset(64, 0))
        assertEquals(0, KeyboardMotion(visible = false, from = 0, to = 0).tabBarInset(64, 0))
    }

    @Test fun floatingKeyboardHidesTheTabsAndKeepsFormattingAvailable() {
        val floating = KeyboardMotion(visible = true, from = 0, to = 0)
        assertEquals(null, floating.tabBarInset(64, 0))
        assertEquals(68, floating.controlsHeight(68, 0))
        val closing = KeyboardMotion(visible = true, from = 280, to = 0)
        assertEquals(0, closing.tabBarInset(64, 0))
        assertEquals(0, closing.controlsHeight(68, 0))
    }

    @Test fun aHardwareKeyboardStripCannotCoverTheTabLabels() {
        assertEquals(24, KeyboardMotion(visible = true, from = 24, to = 24).tabBarInset(64, 24))
        assertEquals(12, KeyboardMotion(visible = true, from = 0, to = 24).tabBarInset(64, 12))
        assertEquals(12, KeyboardMotion(visible = true, from = 24, to = 0).tabBarInset(64, 12))
        assertEquals(0, KeyboardMotion(visible = true, from = 0, to = 280).tabBarInset(64, 12))
    }

    @Test fun editorControlsFollowTheKeyboardInBothDirections() {
        // All keyboard distances exclude space already used by Android navigation.
        val heights = listOf(0, 70, 140, 210, 280)
        for ((from, to) in listOf(0 to 280, 280 to 0)) {
            assertEquals(listOf(0, 17, 34, 51, 68), heights.map { KeyboardMotion(true, from, to).controlsHeight(68, it) })
        }
    }

    @Test fun aKeyboardChangingSizeKeepsAllTheControls() {
        assertEquals(240, KeyboardMotion(true, 140, 260).controlsHeight(240, 156))
        assertEquals(240, KeyboardMotion(true, 140, 140).controlsHeight(240, 140))
        assertEquals(240, KeyboardMotion(true, 0, 0).controlsHeight(240, 140))
        assertEquals(0, KeyboardMotion(visible = false, from = 0, to = 0).controlsHeight(240, 0))
    }
}
