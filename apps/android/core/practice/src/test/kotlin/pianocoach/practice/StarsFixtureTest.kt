package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class StarsFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun everyStarsCaseMatches() {
        val cases = Json.parseToJsonElement(File(fixtures, "stars/stars.json").readText()).jsonObject["cases"]!!.jsonArray
        assertTrue(cases.isNotEmpty())
        for (c in cases.map { it.jsonObject }) {
            val n = { k: String -> c[k]!!.jsonPrimitive.int }
            val stars =
                when (c["mode"]!!.jsonPrimitive.content) {
                    "wait" -> Stars.forWait(n("completedEvents"), n("firstTryEvents"), n("passes"))
                    else -> Stars.forTempo(n("totalEvents"), n("firstTryEvents"), c["finished"]!!.jsonPrimitive.boolean)
                }
            assertEquals(c["name"]!!.jsonPrimitive.content, n("stars"), stars)
        }
    }
}
