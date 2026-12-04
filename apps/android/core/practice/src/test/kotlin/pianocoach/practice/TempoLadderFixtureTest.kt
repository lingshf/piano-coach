package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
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

/** R11 against fixtures/ladder/ladder.json. */
class TempoLadderFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun everyCase() {
        val root = Json.parseToJsonElement(File(fixtures, "ladder/ladder.json").readText()).jsonObject
        assertEquals(TempoLadder.STEPS, root.getValue("steps").jsonArray.map { it.jsonPrimitive.int })
        val cases = root.getValue("cases").jsonArray
        assertTrue(cases.isNotEmpty())
        for (case in cases.map { it.jsonObject }) {
            val id = case.getValue("id").jsonPrimitive.content
            val ladder = TempoLadder(case.getValue("target").jsonPrimitive.int)
            val expected = case.getValue("expected").jsonObject
            val passes = case.getValue("passes").jsonArray.map { it.jsonObject }
            val want = expected.getValue("passes").jsonArray.map { it.jsonObject }
            assertEquals(id, want.size, passes.size)
            for ((n, p) in passes.withIndex()) {
                val w = want[n]
                assertEquals("$id pass ${n + 1} step", w.getValue("step").jsonPrimitive.int, ladder.step)
                assertEquals("$id pass ${n + 1} percent", w.getValue("percent").jsonPrimitive.int, ladder.percent)
                val clean = TempoLadder.clean(p.getValue("wrongNotes").jsonPrimitive.int, p.getValue("missed").jsonPrimitive.int)
                assertEquals("$id pass ${n + 1} clean", w.getValue("clean").jsonPrimitive.boolean, clean)
                assertEquals("$id pass ${n + 1} move", w.getValue("move").jsonPrimitive.content, ladder.pass(clean).wire)
            }
            assertEquals("$id finished", expected.getValue("finished").jsonPrimitive.boolean, ladder.finished)
            assertEquals("$id ladder", expected.getValue("ladder").jsonObject, PracticeHistory.ladderJson(ladder.record()!!))
        }
    }

    @Test
    fun aSessionStartsOnTheLatestSavedEndStepOfThePiece() {
        fun entry(
            id: String,
            at: Long,
            endStep: Int?,
            scoreId: String = "piece",
        ) = HistoryEntry(
            id,
            scoreId,
            "Piece",
            HandSelection.BOTH,
            null,
            0,
            1,
            1,
            false,
            1.0,
            0,
            at,
            1000,
            tempoPercent = 60,
            ladder = endStep?.let { LadderRecord(100, listOf(LadderStep(it, 60, 1, 1)), null, false, it) },
        )
        assertEquals(1, TempoLadder.startStep(emptyList(), "piece"))
        val saved = listOf(entry("a", 1, 2), entry("b", 3, 4), entry("c", 5, null), entry("d", 9, 5, "other"))
        assertEquals(4, TempoLadder.startStep(saved, "piece"))
        assertEquals(4, TempoLadder(100, 4).step)
        val back = PracticeHistory.decode(PracticeHistory.encode(saved))
        assertEquals(saved, back)
        assertNull(back.single { it.id == "c" }.ladder)
    }
}
