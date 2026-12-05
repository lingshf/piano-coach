package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.score.HandSelection
import java.io.File

/** R13 against fixtures/hands/hands.json, each pass graded by a [PracticeSession] on the stage's events. */
class HandsFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun JsonObject.i(k: String) = getValue(k).jsonPrimitive.int

    private fun JsonObject.s(k: String) = getValue(k).jsonPrimitive.content

    @Test
    fun everyCase() {
        val cases =
            Json
                .parseToJsonElement(File(fixtures, "hands/hands.json").readText())
                .jsonObject
                .getValue("cases")
                .jsonArray
        assertTrue(cases.isNotEmpty())
        for (case in cases.map { it.jsonObject }) {
            val id = case.s("id")
            val score = Json.parseToJsonElement(File(fixtures, case.s("score")).readText()).jsonObject
            val byHand = HandSelection.entries.associateWith { h -> score.getValue(h.name.lowercase()).jsonArray.map { it.jsonObject.toExpectedEvent() } }
            val section = case.toSection()
            val goal = case.i("goal")
            val expected = case.getValue("expected").jsonObject
            val plan = HandsPlan.of(byHand::getValue, section, goal)
            assertEquals(
                id,
                expected.getValue("stages").jsonArray.map {
                    val s = it.jsonObject
                    listOf(s.i("stage"), s.s("hands"), s.i("firstEvent"), s.i("lastEvent"), s.i("events"), s.i("needed"))
                },
                plan.stages.map { listOf(it.stage, it.hands.name.lowercase(), it.firstEvent, it.lastEvent, it.events.size, it.needed) },
            )

            val hands = HandsSession(plan)
            val reports = mutableListOf<PracticeReport>()
            var practice: PracticeSession? = null
            var time = 0L
            val passes = case.getValue("passes").jsonArray.map { it.jsonObject }
            val want = expected.getValue("passes").jsonArray.map { it.jsonObject }
            assertEquals(id, want.size, passes.size)
            for ((n, p) in passes.withIndex()) {
                val w = want[n]
                val at = "$id pass ${n + 1}"
                assertEquals("$at stage", w.i("stage"), hands.stage.stage)
                val session =
                    practice
                        ?: PracticeSession(hands.stepEvents, goal = hands.needed, passLimit = hands.passLimit - hands.passes)
                            .also { practice = it }
                repeat(p.i("wrongNotes")) { assertEquals(at, NoteResult.WRONG, session.play(20, time++)) }
                var result = NoteResult.IGNORED
                for (e in session.events) for (pitch in e.pitches) result = session.play(pitch, time++)
                assertTrue(at, result != NoteResult.EVENT_COMPLETED && result != NoteResult.MATCH)
                val clean =
                    session
                        .report(time)
                        .passes
                        .last()
                        .clean
                assertEquals("$at clean", w.s("clean").toBoolean(), clean)
                val move = hands.pass(clean)
                assertEquals("$at move", w.s("move"), move.wire)
                if (move != ChunkMove.STAY) {
                    reports += session.report(time)
                    practice = null
                }
            }
            assertEquals("$id result", expected.s("result"), if (hands.goalReached) "goalReached" else "passLimitReached")
            assertEquals("$id record", expected.getValue("record").jsonObject, PracticeHistory.handsJson(hands.record()))

            val both = section?.select(byHand.getValue(HandSelection.BOTH)) ?: byHand.getValue(HandSelection.BOTH)
            val report = chunkedReport(both.size, reports, hands.goalReached, hands.finished)
            assertEquals(id, passes.size, report.passes.size)
            assertEquals(id, passes.sumOf { it.i("wrongNotes") }, report.wrongNoteCount)
            assertEquals(id, both.size, report.totalEvents)
        }
    }

    @Test
    fun aHandsInTurnSessionIsSavedAndReadBack() {
        val record = HandsRecord(listOf(HandsVisit(1, HandSelection.RIGHT, 3, 2), HandsVisit(2, HandSelection.LEFT, 1, 0)), false)
        val e = HistoryEntry("a", "piece", "Piece", HandSelection.BOTH, null, 3, 4, 2, false, 0.9, 1, 1000, 1000, handsInTurn = record)
        val back = PracticeHistory.decode(PracticeHistory.encode(listOf(e, e.copy(id = "b", handsInTurn = null))))
        assertEquals(record, back.single { it.id == "a" }.handsInTurn)
        assertEquals(null, back.single { it.id == "b" }.handsInTurn)
    }
}
