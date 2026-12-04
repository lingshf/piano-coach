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

/** R12 against fixtures/chunks/chunks.json, each pass graded by a [PracticeSession] on the step's events. */
class ChunksFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun JsonObject.i(k: String) = getValue(k).jsonPrimitive.int

    @Test
    fun everyCase() {
        val cases =
            Json
                .parseToJsonElement(File(fixtures, "chunks/chunks.json").readText())
                .jsonObject
                .getValue("cases")
                .jsonArray
        assertTrue(cases.isNotEmpty())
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
            val goal = case.i("goal")
            val expected = case.getValue("expected").jsonObject
            val plan = ChunkPlan.of(events, goal)

            assertEquals(id, expected.i("sectionEvents"), events.size)
            assertEquals(id, expected.i("playedMeasures"), plan.playedMeasures)
            assertEquals(
                id,
                expected.getValue("chunks").jsonArray.map {
                    val c = it.jsonObject
                    EventRange(c.i("firstEvent"), c.i("lastEvent"), c.i("from"), c.i("to"))
                },
                plan.chunks,
            )
            assertEquals(
                id,
                expected.getValue("steps").jsonArray.map {
                    val s = it.jsonObject
                    ChunkStep(
                        s.i("step"),
                        s.i("firstChunk"),
                        s.i("lastChunk"),
                        EventRange(s.i("firstEvent"), s.i("lastEvent"), s.i("from"), s.i("to")),
                        s.i("needed"),
                    )
                },
                plan.steps,
            )

            val chunks = ChunkSession(plan)
            val reports = mutableListOf<PracticeReport>()
            var practice: PracticeSession? = null
            var time = 0L
            val passes = case.getValue("passes").jsonArray.map { it.jsonObject }
            val want = expected.getValue("passes").jsonArray.map { it.jsonObject }
            assertEquals(id, want.size, passes.size)
            for ((n, p) in passes.withIndex()) {
                val w = want[n]
                val at = "$id pass ${n + 1}"
                assertEquals("$at step", w.i("step"), chunks.step.step)
                val r = chunks.step.range
                val session =
                    practice
                        ?: PracticeSession(
                            events.subList(r.firstEvent, r.lastEvent + 1),
                            goal = chunks.step.needed,
                            passLimit =
                                chunks.passLimit - chunks.passes,
                        ).also { practice = it }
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
                assertEquals(
                    "$at clean",
                    w
                        .getValue("clean")
                        .jsonPrimitive.content
                        .toBoolean(),
                    clean,
                )
                val move = chunks.pass(clean)
                assertEquals("$at move", w.getValue("move").jsonPrimitive.content, move.wire)
                if (move != ChunkMove.STAY) {
                    reports += session.report(time)
                    practice = null
                }
            }
            assertEquals("$id result", expected.getValue("result").jsonPrimitive.content, if (chunks.goalReached) "goalReached" else "passLimitReached")
            assertEquals("$id record", expected.getValue("record").jsonObject, PracticeHistory.chunksJson(chunks.record()))

            val report = chunkedReport(events.size, reports, chunks.goalReached, chunks.finished)
            assertEquals(id, passes.size, report.passes.size)
            assertEquals(id, passes.sumOf { it.i("wrongNotes") }, report.wrongNoteCount)
            assertEquals(id, report.wrongNoteCount, report.measureErrors.sumOf { it.errors })
            assertEquals(id, events.size, report.totalEvents)
        }
    }

    @Test
    fun aChunkedSessionIsSavedAndReadBack() {
        val record = ChunksRecord(listOf(ChunkVisit(1, 0, 1, 3, 2), ChunkVisit(2, 2, 3, 0, 0)), false)
        val e = HistoryEntry("a", "piece", "Piece", HandSelection.RIGHT, null, 3, 3, 2, false, 0.9, 1, 1000, 1000, chunks = record)
        val back = PracticeHistory.decode(PracticeHistory.encode(listOf(e, e.copy(id = "b", chunks = null))))
        assertEquals(record, back.single { it.id == "a" }.chunks)
        assertEquals(null, back.single { it.id == "b" }.chunks)
    }
}
