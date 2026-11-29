package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.input.Midi1Decoder
import pianocoach.score.ExpectedEvent
import pianocoach.score.TempoPoint
import java.io.File

/** Runs every shared tempo fixture (R6) through MIDI 1.0 bytes → [Midi1Decoder] → [TempoSession]. */
class TempoFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun allTempoFixtures() {
        val files = File(fixtures, "tempo").listFiles { f -> f.extension == "json" }!!.sortedBy { it.name }
        assertTrue("no tempo fixtures in $fixtures", files.isNotEmpty())
        files.forEach { run(it) }
    }

    @Test
    fun allComplexTempoFixtures() {
        val files = File(fixtures, "complex/tempo").listFiles { f -> f.extension == "json" }!!.sortedBy { it.name }
        assertTrue("no complex tempo fixtures in $fixtures", files.size >= 2)
        files.forEach { run(it) }
    }

    private fun run(file: File) {
        val fx = Json.parseToJsonElement(file.readText()).jsonObject
        val events = fx.getValue("expected").jsonArray.map { it.jsonObject.toExpectedEvent() }
        checkComplexEvents(fixtures, fx, events)
        val tempoMap =
            fx["tempoMap"]?.jsonArray?.map {
                TempoPoint(
                    it.jsonObject.double("quarter"),
                    it.jsonObject.double("bpm"),
                )
            }
        val session =
            TempoSession(
                events,
                section = fx.toSection(),
                markedBpm = tempoMap?.first()?.bpm ?: fx.double("markedBpm"),
                tempoPercent = fx.int("tempoPercent"),
                countInBeats = fx.int("countInBeats"),
                tempoMap = tempoMap,
            )
        val decoder = Midi1Decoder()
        fx.getValue("input").jsonArray.forEachIndexed { i, el ->
            val step = el.jsonObject
            val t = step.getValue("t").jsonPrimitive.long
            val where = "${file.name} input[$i]"
            when (val type = step.getValue("type").jsonPrimitive.content) {
                "start" -> session.start(t)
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
                    val result = (key as? KeyEvent.Played)?.let { session.play(it.pitch, it.timeMs) } ?: TempoResult.IGNORED
                    assertEquals(where, step.getValue("result").jsonPrimitive.content, result.wire)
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
        assertEquals(name, want.double("elapsedMs"), got.elapsedMs, 1e-6)
        assertEquals(name, want.getValue("finished").jsonPrimitive.boolean, got.finished)

        val grades = want.getValue("grades").jsonArray.map { it.jsonObject }
        assertEquals(name, grades.size, got.grades.size)
        grades.zip(got.grades).forEach { (w, g) ->
            val at = "$name grade ${w.int("event")}"
            assertEquals(at, w.int("event"), g.event)
            assertEquals(at, w.int("measure"), g.measure)
            assertEquals(at, w.double("beat"), g.beat, 1e-6)
            assertEquals(at, w.getValue("grade").jsonPrimitive.content, g.grade.wire)
            val offset = w.getValue("offsetMs")
            if (offset is JsonNull) {
                assertEquals(at, null, g.offsetMs)
            } else {
                assertEquals(at, offset.jsonPrimitive.double, g.offsetMs!!, 1e-6)
            }
        }

        val timing = want.getValue("timing").jsonObject
        assertEquals(name, timing.int("onTime"), got.timing.onTime)
        assertEquals(name, timing.int("early"), got.timing.early)
        assertEquals(name, timing.int("late"), got.timing.late)
        assertEquals(name, timing.int("missed"), got.timing.missed)
        assertEquals(name, timing.double("meanOffsetMs"), got.timing.meanOffsetMs, 1e-6)
        assertEquals(name, timing.double("meanAbsOffsetMs"), got.timing.meanAbsOffsetMs, 1e-6)

        assertEquals(
            name,
            want.getValue("wrongNotes").jsonArray.map {
                val o = it.jsonObject
                TempoWrongNote(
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
    fun tempoIsClampedAndCountInDefaultsToTheFirstMeasure() {
        val threeFour =
            listOf(
                ExpectedEvent(1, 1.0, listOf(60), quarter = 0.0),
                ExpectedEvent(2, 1.0, listOf(62), quarter = 3.0),
            )
        val slow = TempoSession(threeFour, markedBpm = 100.0, tempoPercent = 10)
        assertEquals(50, slow.tempoPercent)
        assertEquals(1200.0, slow.beatMs, 1e-9)
        assertEquals(3, slow.countInBeats)
        assertEquals(listOf(0.0, 1200.0, 2400.0), slow.countInClicks)
        assertEquals(listOf(3600.0, 7200.0), slow.due)
        assertEquals(120, TempoSession(threeFour, tempoPercent = 500).tempoPercent)

        // A pickup bar: the section starts mid-measure; count-in still covers the whole first measure.
        val pickup = listOf(ExpectedEvent(1, 4.0, listOf(60), quarter = 0.0), ExpectedEvent(2, 1.0, listOf(62), quarter = 1.0))
        assertEquals(4, TempoSession(pickup).countInBeats)
    }

    private fun JsonObject.int(k: String) = getValue(k).jsonPrimitive.int

    private fun JsonObject.double(k: String) = getValue(k).jsonPrimitive.double
}
