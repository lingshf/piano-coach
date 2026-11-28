package io.github.lingshf.pianocoach

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import io.github.lingshf.pianocoach.input.FakePianoScripts
import io.github.lingshf.pianocoach.score.ScoreInfo
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.ParameterizedRobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.practice.MeasureErrors
import pianocoach.practice.PracticeSession
import pianocoach.practice.Section
import pianocoach.practice.WrongNote
import pianocoach.score.ExpectedEvent
import java.io.File

/**
 * Every shared practice fixture (fixtures/practice) played by the fake piano through the real
 * screen and MIDI input path: each graded result and the final report must match the fixture.
 */
@RunWith(ParameterizedRobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class FakePianoFixtureTest(private val name: String) {
    companion object {
        @JvmStatic
        @ParameterizedRobolectricTestRunner.Parameters(name = "{0}")
        fun fixtures(): List<Array<Any>> =
            File(fixturesDir, "practice")
                .listFiles { f -> f.name.endsWith(".json") }!!
                .map { arrayOf<Any>(it.name.removeSuffix(".json")) }
                .sortedBy { it[0] as String }
    }

    @get:Rule val compose = createComposeRule()
    private lateinit var rig: FakePianoRig

    @After fun tearDown() = rig.close()

    @Test
    fun theFixturePlaysThroughTheScreenWithTheExpectedResultsAndReport() {
        val text = File(fixturesDir, "practice/$name.json").readText()
        val fx = Json.parseToJsonElement(text).jsonObject
        val events =
            fx["expected"]!!.jsonArray.map {
                val e = it.jsonObject
                ExpectedEvent(e["measure"]!!.jsonPrimitive.int, e["beat"]!!.jsonPrimitive.double, e["pitches"]!!.jsonArray.map { p -> p.jsonPrimitive.int })
            }
        rig = FakePianoRig(compose, ReadyBackend(EventsScore(ScoreInfo("$name.json", name), events, fixtureScore("twinkle"))))
        fx["section"]?.jsonObject?.let { rig.core.setSection(Section(it["from"]!!.jsonPrimitive.int, it["to"]!!.jsonPrimitive.int)) }
        rig.core.setGoal(fx["goal"]?.jsonPrimitive?.int ?: PracticeSession.DEFAULT_GOAL)
        rig.settle()
        rig.connect()
        compose.onNodeWithTag("inputStatus").assertTextEquals("Connected: ${rig.piano.name}")

        val steps = FakePianoScripts.parseFixture(text)
        val input = fx["input"]!!.jsonArray
        assertEquals("every fixture step is scripted", input.size, steps.size)
        steps.zip(input).forEachIndexed { i, (step, raw) ->
            val seqBefore =
                rig.core.practice.view.value
                    ?.feedbackSeq
            rig.send(step)
            rig.settle()
            (raw.jsonObject["result"])?.jsonPrimitive?.content?.let { expected ->
                val v = rig.view
                assertEquals("step $i graded once", seqBefore!! + 1, v.feedbackSeq)
                assertEquals("step $i", expected, v.lastResult?.wire)
            }
        }
        rig.shot("fixture-$name-screen")

        rig.now = fx["reportAt"]!!.jsonPrimitive.long
        val want = fx["report"]!!.jsonObject
        if (rig.core.ui.value.report == null) compose.onNodeWithTag("reportButton").performClick()
        rig.settle()
        // The finished report is shown on its own; any other is taken at reportAt.
        val shown = rig.core.ui.value.report!!
        val report = rig.core.practice.report()!!
        assertEquals(report, shown)
        assertReport(want, report)
        compose.onNodeWithTag("report").assertIsDisplayed()
        compose.onNodeWithText("Accuracy ${"%.0f".format(report.accuracy * 100)}%", substring = true).assertIsDisplayed()
        rig.shot("fixture-$name-report")
    }

    private fun assertReport(want: JsonObject, got: pianocoach.practice.PracticeReport) {
        assertEquals(want["totalEvents"]!!.jsonPrimitive.int, got.totalEvents)
        assertEquals(want["completedEvents"]!!.jsonPrimitive.int, got.completedEvents)
        assertEquals(want["firstTryEvents"]!!.jsonPrimitive.int, got.firstTryEvents)
        assertEquals(want["accuracy"]!!.jsonPrimitive.double, got.accuracy, 1e-6)
        assertEquals(want["wrongNoteCount"]!!.jsonPrimitive.int, got.wrongNoteCount)
        assertEquals(want["elapsedMs"]!!.jsonPrimitive.long, got.elapsedMs)
        assertEquals(want["streak"]!!.jsonPrimitive.int, got.streak)
        assertEquals(want["goalReached"]!!.jsonPrimitive.boolean, got.goalReached)
        assertEquals(want["finished"]!!.jsonPrimitive.boolean, got.finished)
        assertEquals(
            want["passes"]!!.jsonArray.map { it.jsonObject["wrongNotes"]!!.jsonPrimitive.int to it.jsonObject["clean"]!!.jsonPrimitive.boolean },
            got.passes.map { it.wrongNotes to it.clean },
        )
        assertEquals(
            want["wrongNotes"]!!.jsonArray.map {
                val o = it.jsonObject
                WrongNote(
                    o["pass"]!!.jsonPrimitive.int,
                    o["event"]!!.jsonPrimitive.int,
                    o["measure"]!!.jsonPrimitive.int,
                    o["beat"]!!.jsonPrimitive.double,
                    o["expected"]!!.jsonArray.map { p -> p.jsonPrimitive.int },
                    o["played"]!!.jsonPrimitive.int,
                )
            },
            got.wrongNotes,
        )
        assertEquals(
            want["measureErrors"]!!.jsonArray.map { MeasureErrors(it.jsonObject["measure"]!!.jsonPrimitive.int, it.jsonObject["errors"]!!.jsonPrimitive.int) },
            got.measureErrors,
        )
    }
}
