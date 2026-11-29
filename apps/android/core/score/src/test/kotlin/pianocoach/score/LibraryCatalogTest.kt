package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Every bundled piece in `fixtures/library/catalog.json` (D12) loads and matches its catalog entry. */
class LibraryCatalogTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val catalog = Json.parseToJsonElement(File(fixtures, "library/catalog.json").readText()).jsonObject

    private fun JsonObject.list(key: String): List<JsonObject> = getValue(key).jsonArray.map(JsonElement::jsonObject)

    private fun JsonObject.str(key: String): String = getValue(key).jsonPrimitive.content

    private fun JsonObject.int(key: String): Int = getValue(key).jsonPrimitive.int

    @Test
    fun catalogHasSixLevelsAndBilingualTitles() {
        assertEquals(listOf(1, 2, 3, 4, 5, 6), catalog.list("levels").map { it.int("level") })
        for (p in catalog.list("pieces")) {
            val title = p.getValue("title").jsonObject
            assertTrue(title.str("zh").isNotBlank())
            assertTrue(title.str("en").isNotBlank())
        }
    }

    @Test
    fun everyBundledPieceLoadsAndMatchesItsCatalogEntry() {
        val bundled = catalog.list("pieces").filter { it.str("source") == "bundled" }
        assertTrue("no bundled pieces", bundled.size >= 30)
        for (p in bundled) {
            val id = p.str("id")
            val score = PerformanceScore.parse(File(fixtures, p.str("file")).readText())
            assertNotNull(id, score)
            assertEquals("$id measures", p.int("measures"), score!!.measures.size)
            assertEquals("$id tempo", p.getValue("tempo").jsonPrimitive.double, score.tempo, 1e-6)
            assertFalse("$id has no events", score.events(HandSelection.BOTH).isEmpty())
        }
    }
}
