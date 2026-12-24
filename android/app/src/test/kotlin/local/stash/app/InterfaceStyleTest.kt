package local.stash.app

import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class InterfaceStyleTest {
    @Test fun checkedChoicesChangeEmphasisWithoutChangingRowSize() {
        val plain = StashType.menuLabel(false)
        val checked = StashType.menuLabel(true)
        assertEquals(16.sp, plain.fontSize)
        assertEquals(plain.copy(fontWeight = FontWeight.Bold), checked)
        assertTrue(plain.fontWeight!! > StashType.supporting.fontWeight!!)
        assertEquals(48.dp, StashSize.control)
        assertEquals(12.dp, StashSize.menuInset + StashSize.menuInset)
    }

    @Test fun labelsAndLocationsStaySecondary() {
        assertEquals(14.sp, StashType.supporting.fontSize)
        assertEquals(FontWeight.Normal, StashType.supporting.fontWeight)
        assertTrue(StashType.resultTitle.fontSize > StashType.supporting.fontSize)
        assertTrue(StashType.propertyValue.fontSize > StashType.propertyLabel.fontSize)
        assertTrue(StashType.propertyValue.fontWeight!! > StashType.propertyLabel.fontWeight!!)
        assertTrue(StashType.panelHeading.fontSize < StashType.section.fontSize)
        assertTrue(StashType.searchField.fontSize > StashType.body.fontSize)
        assertEquals(FontWeight.Bold, StashType.calendarDay(true).fontWeight)
    }
}
