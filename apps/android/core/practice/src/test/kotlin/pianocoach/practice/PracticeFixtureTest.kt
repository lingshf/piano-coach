package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.input.Midi1Decoder
import java.io.File

/**
 * Runs every shared practice fixture through the same path the app uses:
 * MIDI 1.0 bytes → [Midi1Decoder] (Input, R2) → [PracticeSession] (Practice, R3–R5).
 */
class PracticeFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun allPracticeFixtures() {
        val files = File(fixtures, "practice").listFiles { f -> f.extension == "json" }!!.sortedBy { it.name }
        assertTrue("no practice fixtures in $fixtures", files.isNotEmpty())
        files.forEach { run(it) }
    }

    @Test
    fun allComplexPracticeFixtures() {
        val files = File(fixtures, "complex/practice").listFiles { f -> f.extension == "json" }!!.sortedBy { it.name }
        assertTrue("no complex practice fixtures in $fixtures", files.size >= 4)
        files.forEach { run(it) }
    }

    private fun run(file: File) {
        val fx = Json.parseToJsonElement(file.readText()).jsonObject
        val events = fx.getValue("expected").jsonArray.map { it.jsonObject.toExpectedEvent() }
        checkComplexEvents(fixtures, fx, events)
        val section = fx.toSection()
        val session = PracticeSession(events, section, goal = fx["goal"]?.jsonPrimitive?.int ?: PracticeSession.DEFAULT_GOAL)
        val decoder = Midi1Decoder()

        fx.getValue("input").jsonArray.forEachIndexed { i, el ->
            val step = el.jsonObject
            val t = step.getValue("t").jsonPrimitive.long
            val where = "${file.name} input[$i]"
            when (val type = step.getValue("type").jsonPrimitive.content) {
                "pause" -> session.pause(t)
                "resume" -> session.resume(t)
                "on", "off" -> {
                    val pitch = step.int("pitch")
                    val bytes =
                        if (type == "on") {
                            byteArrayOf(0x90.toByte(), pitch.toByte(), step.int("velocity").toByte())
                        } else {
                            byteArrayOf(0x80.toByte(), pitch.toByte(), 0)
                        }
                    val key = decoder.decode(bytes, timeMs = t).single()
                    val result = (key as? KeyEvent.Played)?.let { session.play(it.pitch, it.timeMs) }
                    assertEquals(where, step["result"]?.jsonPrimitive?.content, result?.wire)
                }
                else -> error("$where: unknown type $type")
            }
        }

        val want = fx.getValue("report").jsonObject
        val got = session.report(fx.getValue("reportAt").jsonPrimitive.long)
        val name = file.name
        assertEquals(name, want.int("totalEvents"), got.totalEvents)
        assertEquals(name, want.int("completedEvents"), got.completedEvents)
        assertEquals(name, want.int("firstTryEvents"), got.firstTryEvents)
        assertEquals(name, want.double("accuracy"), got.accuracy, 1e-6)
        assertEquals(name, want.int("wrongNoteCount"), got.wrongNoteCount)
        assertEquals(name, want.getValue("elapsedMs").jsonPrimitive.long, got.elapsedMs)
        assertEquals(name, want.int("streak"), got.streak)
        assertEquals(name, want.getValue("goalReached").jsonPrimitive.boolean, got.goalReached)
        assertEquals(name, want.getValue("finished").jsonPrimitive.boolean, got.finished)
        assertEquals(
            name,
            want.getValue("passes").jsonArray.map {
                PassSummary(
                    it.jsonObject.int("wrongNotes"),
                    it.jsonObject
                        .getValue("clean")
                        .jsonPrimitive.boolean,
                )
            },
            got.passes,
        )
        assertEquals(
            name,
            want.getValue("wrongNotes").jsonArray.map {
                val o = it.jsonObject
                WrongNote(
                    o.int("pass"),
                    o.int("event"),
                    o.int("measure"),
                    o.double("beat"),
                    o.getValue("expected").jsonArray.map { p -> p.jsonPrimitive.int },
                    o.int("played"),
                )
            },
            got.wrongNotes,
        )
        assertEquals(
            name,
            want.getValue("measureErrors").jsonArray.map {
                MeasureErrors(it.jsonObject.int("measure"), it.jsonObject.int("errors"))
            },
            got.measureErrors,
        )
    }

    @Test
    fun releasesAreNeverGraded() {
        val key = Midi1Decoder().decode(byteArrayOf(0x93.toByte(), 60, 0), timeMs = 0).single()
        assertNull((key as? KeyEvent.Played))
    }

    private fun JsonObject.int(k: String) = getValue(k).jsonPrimitive.int

    private fun JsonObject.double(k: String) = getValue(k).jsonPrimitive.double
}
