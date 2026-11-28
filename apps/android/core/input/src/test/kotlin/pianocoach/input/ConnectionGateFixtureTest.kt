package pianocoach.input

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

/** Runs every shared connection fixture in `fixtures/input` (R2.3) through [ConnectionGate]. */
class ConnectionGateFixtureTest {

    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun allInputFixtures() {
        val files = File(fixtures, "input").listFiles { f -> f.extension == "json" }.orEmpty().sortedBy { it.name }
        assertTrue("no input fixtures in $fixtures", files.isNotEmpty())
        for (file in files) {
            val gate = ConnectionGate()
            var connects = 0
            val steps = Json.parseToJsonElement(file.readText()).jsonObject["steps"]!!.jsonArray
            steps.forEachIndexed { i, el ->
                val step = el.jsonObject
                when (val op = step["op"]!!.jsonPrimitive.content) {
                    "connect" -> assertEquals("${file.name} step $i", ++connects, gate.connect())
                    "disconnect" -> gate.disconnect()
                    "lost" -> gate.lost()
                    "note" -> assertEquals(
                        "${file.name} step $i pitch ${step["pitch"]}",
                        step["delivered"]!!.jsonPrimitive.boolean,
                        gate.accepts(step["connection"]!!.jsonPrimitive.int),
                    )
                    else -> error("${file.name}: unknown op $op")
                }
            }
        }
    }
}
