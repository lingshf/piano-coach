package io.github.lingshf.pianocoach

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.input.FakeStep
import io.github.lingshf.pianocoach.input.OutMessage
import io.github.lingshf.pianocoach.ui.AppCore
import io.github.lingshf.pianocoach.ui.PracticeMode
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.practice.Section
import pianocoach.practice.TempoGrade
import pianocoach.practice.TempoResult
import pianocoach.practice.TempoSession
import java.io.File

/** AN11 on the real screen: a tempo run played on the fake piano, with count-in and metronome. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class TempoJourneyTest {
    @get:Rule val compose = createComposeRule()

    /** Moves the app clock and the tempo loop's virtual time together, in loop-sized steps. */
    private fun FakePianoRig.advanceTo(t: Long) {
        while (now < t) {
            val step = minOf(AppCore.TEMPO_TICK_MS, t - now)
            now += step
            scope.advanceTimeBy(step)
        }
        scope.runCurrent()
    }

    @Test
    fun aTempoRunOnTheFakePianoIsGradedOnTimeEarlyLateAndMissed() {
        val rig =
            FakePianoRig(
                compose,
                ReadyBackend(fixtureScore("twinkle"), File(fixturesDir, "verovio/twinkle.page1.svg").readText()),
            )
        rig.now = 1000
        rig.core.setSection(Section(1, 4))
        rig.core.setMetronome(true)
        rig.settle()
        rig.connect()

        // The settings chip opens the practice settings over the score.
        compose.onNodeWithTag("settingsChip").assertTextEquals("Both · Wait · m. 1–4").performClick()
        rig.settle()
        compose.onNodeWithTag("practice-mode-tempo").performScrollTo().performClick()
        rig.settle()
        rig.closeSheet()
        assertEquals(PracticeMode.TEMPO, rig.core.ui.value.mode)
        compose.onNodeWithTag("settingsChip").assertTextEquals("Both · 100 % · m. 1–4")
        val ready = rig.core.tempo.view.value!!
        compose.onNodeWithTag("feedback").assertTextContains("Press Start", substring = true)
        rig.shot("tempo-1-ready")

        val events = rig.core.sectionEvents()
        val plan = TempoSession(events, null, ready.bpm, 100)
        assertEquals(ready.countInBeats, plan.countInBeats)

        compose.onNodeWithTag("tempoStart").performClick()
        rig.settle()
        val start = rig.now
        compose.onNodeWithTag("tempoStart").assertDoesNotExist()
        compose.onNodeWithTag("pause").assertIsEnabled()
        rig.advanceTo(start + (plan.beatMs * 1.5).toLong())
        rig.settle()
        compose.onNodeWithTag("feedback").assertTextContains("Count-in 2/", substring = true)
        rig.shot("tempo-2-count-in")

        // Event 1 early, 2 late, 3 a wrong note then on time, 4 missed, the rest on time.
        val missed = 4
        val steps =
            events.indices
                .filter { it != missed }
                .flatMap { i ->
                    val offset =
                        when (i) {
                            1 -> -170
                            2 -> 180
                            else -> 20
                        }
                    val at = start + plan.due[i].toLong() + offset
                    val wrong = if (i == 3) listOf(FakeStep(at - 60, FakeStep.Type.ON, 30, 80), FakeStep(at - 30, FakeStep.Type.OFF, 30)) else emptyList()
                    wrong + events[i].pitches.flatMap { p -> listOf(FakeStep(at, FakeStep.Type.ON, p, 80), FakeStep(at + 150, FakeStep.Type.OFF, p)) }
                }.sortedBy { it.atMs }
        var shotRunning = false
        for (s in steps) {
            rig.advanceTo(s.atMs)
            rig.send(s)
            if (!shotRunning &&
                rig.core.tempo.view.value!!
                    .lastResult == TempoResult.WRONG
            ) {
                rig.settle()
                compose.onNodeWithTag("feedback").assertTextContains("Wrong note", substring = true)
                rig.shot("tempo-3-wrong-note")
                shotRunning = true
            }
        }
        rig.advanceTo(start + plan.due.last().toLong() + 1000)
        rig.settle()

        val report = rig.core.ui.value.tempoReport!!
        assertTrue(report.finished)
        val grades = report.grades.associate { it.event to it.grade }
        assertEquals(TempoGrade.EARLY, grades[1])
        assertEquals(TempoGrade.LATE, grades[2])
        assertEquals(TempoGrade.ON_TIME, grades[3])
        assertEquals(TempoGrade.MISSED, grades[missed])
        assertEquals(events.size - 3, report.timing.onTime)
        assertEquals(1, report.wrongNoteCount)
        compose.onNodeWithTag("tempoReport").assertIsDisplayed()
        compose
            .onNodeWithTag("timingCounts")
            .assertTextContains("On time ${events.size - 3} · early 1 · late 1 · missed 1")
        rig.shot("tempo-4-report")

        // The count-in and metronome sound on this device, never on the piano: accented first.
        assertTrue(
            rig.piano.received.value
                .none { it.type == OutMessage.Type.ON },
        )
        val clicks = rig.synth.played.filter { it in setOf(AppCore.CLICK, AppCore.CLICK_ACCENT) }
        assertEquals(AppCore.CLICK_ACCENT, clicks.first())
        assertTrue("a click every beat", clicks.size >= plan.countInBeats + (plan.due.last() - plan.due.first()) / plan.beatMs)
        rig.close()
    }
}
