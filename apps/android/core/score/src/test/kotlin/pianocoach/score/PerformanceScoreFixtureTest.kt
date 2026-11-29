package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import kotlin.math.roundToLong

/** R8 against `fixtures/complex` and, for scores without repeats or jumps, against the R1 fixtures. */
class PerformanceScoreFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val complex = File(fixtures, "complex")

    private fun names(dir: File) =
        dir
            .listFiles()!!
            .filter { it.name.endsWith(".musicxml") }
            .map { it.name.removeSuffix(".musicxml") }
            .sorted()

    @Test
    fun complexScoresGiveTheExpectedEventsMeasuresAndTempoMap() {
        val names = names(File(complex, "scores"))
        assertTrue("no complex scores in $complex", names.size >= 6)
        for (name in names) {
            val score = PerformanceScore.parse(File(complex, "scores/$name.musicxml").readText())!!
            val want = Json.parseToJsonElement(File(complex, "expected/$name.expected-events.json").readText()).jsonObject
            assertEquals("$name tempo", want.getValue("tempo").jsonPrimitive.double, score.tempo, 1e-6)
            assertEquals(
                "$name tempoMap",
                want.getValue("tempoMap").jsonArray.map { it.jsonObject.let { o -> listOf(o.d("quarter"), o.d("bpm")) } },
                score.tempoMap.map { listOf(r(it.quarter), r(it.bpm)) },
            )
            assertEquals(
                "$name measures",
                want.getValue("measures").jsonArray.map { it.jsonObject.let { o -> listOf(o.i("measure"), o.i("occurrence"), o.d("quarter"), o.d("length")) } },
                score.measures.map { listOf(it.measure, it.occurrence, r(it.quarter), r(it.length)) },
            )
            for (hands in HandSelection.entries) {
                val key = hands.name.lowercase()
                assertEquals("$name/$key", want.getValue(key).jsonArray.map(::wireJson), score.events(hands).map(::wireEvent))
            }
        }
    }

    @Test
    fun scoresWithoutRepeatsGiveExactlyTheR1Events() {
        val names = names(File(fixtures, "scores"))
        assertTrue(names.isNotEmpty())
        for (name in names) {
            val score = PerformanceScore.parse(File(fixtures, "scores/$name.musicxml").readText())!!
            assertTrue(name, score.linear)
            val want = Json.parseToJsonElement(File(fixtures, "expected/$name.expected-events.json").readText()).jsonObject
            for (hands in HandSelection.entries) {
                val key = hands.name.lowercase()
                assertEquals("$name/$key", want.getValue(key).jsonArray.map(::wireJson), score.events(hands).map(::wireEvent))
            }
        }
    }

    @Test
    fun everyRejectedScoreIsRejectedNamingItsMeasure() {
        val reasons = Json.parseToJsonElement(File(complex, "rejected/rejected.json").readText()).jsonObject
        val names = names(File(complex, "rejected"))
        assertEquals(reasons.keys.sorted(), names)
        for (name in names) {
            try {
                PerformanceScore.parse(File(complex, "rejected/$name.musicxml").readText())
                fail("$name was not rejected")
            } catch (e: ScoreRejectedException) {
                val measure =
                    reasons
                        .getValue(name)
                        .jsonPrimitive.content
                        .substringBefore(':')
                assertTrue("$name: ${e.message}", e.message!!.startsWith("$measure:"))
            }
        }
    }

    @Test
    fun aRepeatedPassStartsAgainAndTheTempoMapIsSummedPiecewise() {
        val score = PerformanceScore.parse(File(complex, "scores/synthetic-ds-coda.musicxml").readText())!!
        assertFalse(score.linear)
        val map = score.tempoMap
        val q = map[1].quarter + 1.0
        assertEquals(map[0].quarter.let { (map[1].quarter - it) * 60000 / map[0].bpm } + 60000 / map[1].bpm, score.timeMs(q), 1e-6)
        assertEquals(map[1].bpm, PerformanceScore.bpmAt(map, map[1].quarter), 0.0)
    }

    @Test
    fun timewiseScoresAreLeftToVerovio() {
        val xml = """<?xml version="1.0"?><score-timewise version="4.0"><part-list/></score-timewise>"""
        assertEquals(null, PerformanceScore.parse(xml))
    }

    private fun r(v: Double) = (v * 1e6).roundToLong() / 1e6

    private fun JsonObject.d(k: String) = r(getValue(k).jsonPrimitive.double)

    private fun JsonObject.i(k: String) = getValue(k).jsonPrimitive.int

    private fun wireJson(e: JsonElement): Map<String, Any> {
        val o = e.jsonObject
        val out = linkedMapOf<String, Any>("quarter" to o.d("quarter"), "measure" to o.i("measure"), "beat" to o.d("beat"))
        out["occurrence"] = o["occurrence"]?.jsonPrimitive?.int ?: 1
        out["pitches"] = o.getValue("pitches").jsonArray.map { it.jsonPrimitive.int }
        out["graces"] = o["graces"]?.jsonArray?.map { it.jsonPrimitive.int }.orEmpty()
        out["ornaments"] = o["ornaments"]?.jsonArray?.map { it.jsonPrimitive.int }.orEmpty()
        out["arpeggio"] = o["arpeggio"]?.jsonPrimitive?.boolean ?: false
        return out
    }

    private fun wireEvent(e: ExpectedEvent): Map<String, Any> =
        linkedMapOf(
            "quarter" to r(e.quarter),
            "measure" to e.measure,
            "beat" to r(e.beat),
            "occurrence" to e.occurrence,
            "pitches" to e.pitches,
            "graces" to e.graces,
            "ornaments" to e.ornaments,
            "arpeggio" to e.arpeggio,
        )
}
