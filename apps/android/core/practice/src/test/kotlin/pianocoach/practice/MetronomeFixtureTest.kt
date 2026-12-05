package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection
import pianocoach.score.PlayedMeasure
import pianocoach.score.TempoPoint
import java.io.File

/** R14 against fixtures/metronome/metronome.json. */
class MetronomeFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun JsonObject.d(k: String) = getValue(k).jsonPrimitive.double

    private fun JsonObject.i(k: String) = getValue(k).jsonPrimitive.int

    @Test
    fun everyCase() {
        val cases =
            Json
                .parseToJsonElement(File(fixtures, "metronome/metronome.json").readText())
                .jsonObject
                .getValue("cases")
                .jsonArray
        assertTrue(cases.size >= 7)
        for (case in cases.map { it.jsonObject }) {
            val id = case.getValue("id").jsonPrimitive.content
            val score = Json.parseToJsonElement(File(fixtures, case.getValue("score").jsonPrimitive.content).readText()).jsonObject
            val hands =
                HandSelection.valueOf(
                    case
                        .getValue("hands")
                        .jsonPrimitive.content
                        .uppercase(),
                )
            val all = score.getValue(hands.name.lowercase()).jsonArray.map { it.jsonObject.toExpectedEvent() }
            val events = case.toSection()?.select(all) ?: all
            val measures =
                score.getValue("measures").jsonArray.map {
                    it.jsonObject.let { m -> PlayedMeasure(m.i("measure"), m.i("occurrence"), m.d("quarter"), m.d("length")) }
                }
            val tempoMap = score.getValue("tempoMap").jsonArray.map { it.jsonObject.let { t -> TempoPoint(t.d("quarter"), t.d("bpm")) } }
            val plan = Metronome.plan(events, measures, tempoMap, case.i("tempoPercent"))
            val want = case.getValue("expected").jsonObject
            assertEquals(id, want.i("countInBeats"), plan.countInBeats)
            assertEquals(id, want.d("beatMs"), plan.beatMs, 1e-6)
            assertEquals(id, want.d("firstEventMs"), plan.firstEventMs, 1e-6)
            val countIn = want.getValue("countIn").jsonArray.map { it.jsonObject }
            assertEquals(id, countIn.size, plan.countIn.size)
            countIn.zip(plan.countIn).forEachIndexed { k, (w, c) ->
                assertEquals("$id countIn[$k]", w.d("timeMs"), c.timeMs, 1e-6)
                assertEquals("$id countIn[$k]", w.getValue("accent").jsonPrimitive.boolean, c.accent)
            }
            val clicks = want.getValue("clicks").jsonArray.map { it.jsonObject }
            assertEquals(
                "$id clicks",
                clicks.map {
                    listOf(it.i("measure"), it.i("occurrence"), it.d("quarter"))
                },
                plan.clicks.map { listOf(it.measure, it.occurrence, it.quarter) },
            )
            clicks.zip(plan.clicks).forEachIndexed { k, (w, c) ->
                assertEquals("$id clicks[$k]", w.d("timeMs"), c.timeMs, 1e-6)
                assertEquals("$id clicks[$k]", w.getValue("accent").jsonPrimitive.boolean, c.accent)
            }
        }
    }

    @Test
    fun aSectionOfOnlyThePickupDoesNotBorrowTheNextBar() {
        // R14.1/R14.2: the next measure stands in for a pickup only inside the section's played range.
        val measures = listOf(PlayedMeasure(0, 1, 0.0, 1.0), PlayedMeasure(1, 1, 1.0, 3.0))
        val pickup = listOf(ExpectedEvent(0, 1.0, listOf(67), quarter = 0.0))
        assertEquals(2, Metronome.countInBeats(pickup, measures))
        assertEquals(3, Metronome.countInBeats(pickup + ExpectedEvent(1, 1.0, listOf(72), quarter = 1.0), measures))
    }
}
