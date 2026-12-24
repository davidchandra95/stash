package local.stash.editor

import kotlinx.serialization.json.Json
import local.stash.document.Node
import org.junit.Assert.assertEquals
import org.junit.Test

class PhoneTypographyTest {
    @Test fun writingPreferencesAffectParagraphsButKeepTheHeadingAndQuoteRhythm() {
        val body = BlockStyle("text")
        assertEquals(34f, body.lineHeight(2f), .01f)
        assertEquals(27.625f, body.copy(level = 2).lineHeight(2f), .01f)
        assertEquals(24.31f, body.copy(level = 3).lineHeight(2f), .01f)
        assertEquals(27.608f, body.copy(quoted = true).lineHeight(2f), .01f)
    }

    @Test fun theFollowingLineCarriesTheMarginEvenWhenEmpty() {
        val doc = Node.read(Json.parseToJsonElement("""
            {"type":"doc","content":[
              {"type":"heading","attrs":{"level":2}},
              {"type":"paragraph"},
              {"type":"paragraph"},
              {"type":"paragraph"}
            ]}
        """))
        assertEquals(listOf(0, 9, 12, 12), Projection(doc).blocks.map { it.style.before })
    }

    @Test fun marginsMeetAndAQuoteGetsOneOpeningMark() {
        val doc = Node.read(Json.parseToJsonElement("""
            {"type":"doc","content":[
              {"type":"paragraph"},
              {"type":"heading","attrs":{"level":2}},
              {"type":"blockquote","content":[{"type":"paragraph"},{"type":"paragraph"}]},
              {"type":"heading","attrs":{"level":3}}
            ]}
        """))
        val blocks = Projection(doc).blocks.map { it.style }
        assertEquals(0, blocks[0].before)
        assertEquals(29, blocks[1].before)
        assertEquals(23, blocks[2].before)
        assertEquals(Marker.Quote, blocks[2].marker)
        assertEquals(null, blocks[3].marker)
        assertEquals(30, blocks[3].indent)
        assertEquals(23, blocks[4].before)
        assertEquals(0, blocks[4].indent)
    }
}
