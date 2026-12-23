package local.stash.document

import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class NoteContentTest {
    private val fixtures = File(System.getProperty("stash.fixtures"), "editor")

    @Test fun keepsEveryFixtureDocument() {
        var count = 0
        for (name in listOf("edits", "typing", "tables")) {
            for (case in Json.parseToJsonElement(fixtures.resolve("$name.json").readText()).jsonArray) {
                val doc = case.jsonObject.getValue("doc").jsonObject
                assertEquals(doc, NoteContent.read(NoteContent.write(doc)))
                count++
            }
        }
        assertTrue("Only $count documents", count > 400)
    }

    @Test fun keepsWhatItDoesNotKnow() {
        val text = """{"type":"doc","future":1.0,"content":[{"type":"hologram","attrs":{"z":1,"a":null,"n":12345678901234567890}}]}"""
        assertEquals(text, NoteContent.write(NoteContent.read(text)))
    }
}
