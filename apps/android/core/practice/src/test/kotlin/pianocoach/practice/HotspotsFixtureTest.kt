package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.score.HandSelection
import java.io.File

/** R10 against fixtures/hotspots/hotspots.json. */
class HotspotsFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun counts(list: JsonElement) =
        list.jsonArray.map {
            MeasureErrors(
                it.jsonObject
                    .getValue("measure")
                    .jsonPrimitive.int,
                it.jsonObject
                    .getValue("count")
                    .jsonPrimitive.int,
            )
        }

    private fun hands(name: String) = HandSelection.valueOf(name.uppercase())

    @Test
    fun everyCase() {
        val root = Json.parseToJsonElement(File(fixtures, "hotspots/hotspots.json").readText()).jsonObject
        val cases = root.getValue("cases").jsonArray
        assertTrue(cases.isNotEmpty())
        for (case in cases.map { it.jsonObject }) {
            val id = case.getValue("id").jsonPrimitive.content
            val score = Json.parseToJsonElement(File(fixtures, case.getValue("score").jsonPrimitive.content).readText()).jsonObject
            val eventsOf = { h: HandSelection -> score.getValue(h.name.lowercase()).jsonArray.map { it.jsonObject.toExpectedEvent() } }
            val sessions = case.getValue("sessions").jsonArray.map(::counts)
            val expected = case.getValue("expected").jsonObject

            // The latest view is a single session's counts; the cumulative one sums saved sessions.
            val entries = sessions.mapIndexed { i, s -> entry("$i", s) } + entry("old", null) + entry("other", listOf(MeasureErrors(1, 9)), "another")
            val summed = Hotspots.cumulative(entries, "piece")
            val hotspots = Hotspots.rank(summed, Hotspots.measures(eventsOf(HandSelection.BOTH)))
            assertEquals(id, counts(expected.getValue("hotspots")), hotspots)

            val target = Hotspots.section(hotspots, hands(case.getValue("hands").jsonPrimitive.content), eventsOf)
            val want = expected["section"]
            if (want == null || want is JsonNull) {
                assertNull(id, target)
                continue
            }
            val w = want.jsonObject

            fun i(k: String) = w.getValue(k).jsonPrimitive.int
            assertEquals(id, hands(w.getValue("hands").jsonPrimitive.content), target!!.hands)
            assertEquals(id, Section(i("from"), i("to"), i("fromOccurrence")), target.section)
            val all = eventsOf(target.hands)
            val selected = target.section.select(all)
            assertEquals("$id first event", i("firstEvent"), all.indexOfFirst { it === selected.first() })
            assertEquals("$id last event", i("lastEvent"), all.indexOfFirst { it === selected.last() })
        }
    }

    @Test
    fun savedCountsSurviveAndOldSessionsHaveNone() {
        val e = entry("a", listOf(MeasureErrors(3, 1), MeasureErrors(7, 12)))
        val clean = entry("b", emptyList())
        val back = PracticeHistory.decode(PracticeHistory.encode(listOf(e, clean, entry("c", null))))
        assertEquals(listOf(MeasureErrors(3, 1), MeasureErrors(7, 12)), back.single { it.id == "a" }.measureMistakes)
        assertEquals(emptyList<MeasureErrors>(), back.single { it.id == "b" }.measureMistakes)
        assertNull(back.single { it.id == "c" }.measureMistakes)
    }

    private fun entry(
        id: String,
        mistakes: List<MeasureErrors>?,
        scoreId: String = "piece",
    ) = HistoryEntry(id, scoreId, "Piece", HandSelection.BOTH, null, 3, 1, 0, false, 0.5, 1, 1000, 1000, measureMistakes = mistakes)
}
