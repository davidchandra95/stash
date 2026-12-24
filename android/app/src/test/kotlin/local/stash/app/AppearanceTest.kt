package local.stash.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AppearanceTest {
    @Test fun defaultsFollowThePhone() {
        val defaults = Appearance.read(emptyMap<String, Any>())
        assertEquals(Appearance(ColorMode.AUTO, Accent.BLUE, checkboxLeft = false, compact = false, counts = true, animations = true), defaults)
        assertFalse(defaults.colors(systemDark = false).isDark)
        assertTrue(defaults.colors(systemDark = true).isDark)
    }

    @Test fun explicitModeOverridesThePhoneForEveryAccent() {
        for (accent in Accent.entries) {
            val light = Appearance(ColorMode.LIGHT, accent).colors(systemDark = true)
            val dark = Appearance(ColorMode.DARK, accent).colors(systemDark = false)
            assertFalse(light.isDark)
            assertTrue(dark.isDark)
            assertEquals(accent.light, light.accent)
            assertEquals(accent.dark, dark.accent)
        }
    }

    @Test fun readsSavedChoicesAndIgnoresUnrelatedPreferences() {
        val saved = mapOf("colorMode" to "DARK", "accent" to "TEAL", "checkboxLeft" to true,
            "compact" to true, "counts" to false, "animations" to false, "hasCovers" to true)
        assertEquals(Appearance(ColorMode.DARK, Accent.TEAL, checkboxLeft = true, compact = true, counts = false, animations = false),
            Appearance.read(saved))
    }

    @Test fun unknownValuesFallBackIndividually() {
        val saved = mapOf("colorMode" to "unknown", "accent" to 1, "compact" to true, "counts" to "yes")
        assertEquals(Appearance(compact = true), Appearance.read(saved))
    }
}
