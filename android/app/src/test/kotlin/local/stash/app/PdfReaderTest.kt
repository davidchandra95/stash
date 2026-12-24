package local.stash.app

import local.stash.storage.PdfFile
import org.junit.Assert.*
import org.junit.Test

class PdfReaderTest {
    private val paper = PdfSize(600, 800)
    private val book = PdfFile("id", "Guide", "hash", true, 2, 1.5f, .5f, .25f)

    @Test fun pageActionsStayOnTheTargetOfAJumpAndFollowScrolling() {
        assertFalse(useNextPage(height = 270, offset = 0, viewport = 700))
        assertFalse(useNextPage(height = 270, offset = 105, viewport = 700))
        assertTrue(useNextPage(height = 270, offset = 210, viewport = 700))
        assertFalse(useNextPage(height = 980, offset = 620, viewport = 700))
        assertTrue(useNextPage(height = 980, offset = 850, viewport = 700))
    }

    @Test fun differentPaperSizesKeepTheirAspectRatioAtEveryScale() {
        assertEquals(800, paper.heightAt(600))
        assertEquals(450, PdfSize(800, 600).heightAt(600))
        assertEquals(PdfSize(1200, 1600), paper.bitmapAt(1200))
    }

    @Test fun renderLimitsApplyToWideAndTallScans() {
        for (source in listOf(PdfSize(600, 800), PdfSize(1, 100000), PdfSize(100000, 1), PdfSize(15000, 15000))) {
            val result = source.bitmapAt(18000)
            assertTrue(result.width in 1..4096)
            assertTrue(result.height in 1..4096)
            assertTrue(result.width * result.height < 2_505_000)
        }
    }

    @Test fun theStoredPositionScalesWithScreenWidthAndStaysWithinTheDocument() {
        val portrait = PdfViewport(book, 600, 20, 2, paper)
        assertEquals(1, portrait.list.firstVisibleItemIndex)
        assertEquals(305, portrait.list.firstVisibleItemScrollOffset)
        assertEquals(150, portrait.pan.value)
        val landscape = PdfViewport(book, 1200, 20, 2, paper)
        assertEquals(605, landscape.list.firstVisibleItemScrollOffset)
        assertEquals(300, landscape.pan.value)
        val fitted = PdfViewport(book.copy(zoom = .8f), 600, 20, 2, paper)
        assertEquals(0, fitted.pan.value)
    }
}
