package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.practice.Section
import pianocoach.score.HandSelection

/** R12.6: section, hands and goal edits leave a chunked run under way alone until its next start. */
@OptIn(ExperimentalCoroutinesApi::class)
class ChunksSettingsTest {
    @Test
    fun editingTheGoalPreservesTheRunningChunkUntilTheNextStart() =
        runTest(UnconfinedTestDispatcher()) {
            val score = fixtureScore("c-major-scale")
            val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 32)
            val core =
                AppCore(
                    backgroundScope,
                    ReadyBackend(score),
                    SilentSynth(),
                    keys,
                    clockMs = { testScheduler.currentTime + 1000 },
                )
            runCurrent()
            core.setGoal(3)
            core.setChunks(true)
            val first = core.practice.view.value!!
            first.current.pitches.forEach { check(keys.tryEmit(KeyEvent.Played(it, 90, 1000))) }
            runCurrent()
            val begun = core.practice.view.value!!
            assertTrue(begun.started)
            assertEquals(1, begun.cursor)
            assertEquals(2, begun.goal)
            core.setGoal(1)
            val after = core.practice.view.value!!
            assertEquals("R12.6 keeps the active pass and cursor", begun.current, after.current)
            assertEquals("R12.6 keeps the active step requirement", 2, after.goal)
            core.restartPractice()
            assertEquals(
                1,
                core.practice.view.value!!
                    .goal,
            )
            assertEquals(
                0,
                core.practice.view.value!!
                    .cursor,
            )
        }

    @Test
    fun handsAndSectionEditsWaitForTheNextStartOfARunningChunk() =
        runTest(UnconfinedTestDispatcher()) {
            val score = fixtureScore("c-major-scale")
            val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 32)
            val core =
                AppCore(
                    backgroundScope,
                    ReadyBackend(score),
                    SilentSynth(),
                    keys,
                    clockMs = { testScheduler.currentTime + 1000 },
                )
            runCurrent()
            core.setChunks(true)
            core.practice.view.value!!
                .current.pitches
                .forEach { check(keys.tryEmit(KeyEvent.Played(it, 90, 1000))) }
            runCurrent()
            val begun = core.practice.view.value!!
            core.setHands(HandSelection.LEFT)
            core.setSection(Section(2, 2))
            assertEquals(begun, core.practice.view.value)
            assertEquals(HandSelection.LEFT, core.ui.value.hands)
            core.restartPractice()
            assertEquals(
                0,
                core.practice.view.value!!
                    .cursor,
            )
            assertTrue(
                core.practice.view.value!!
                    .current.pitches
                    .isNotEmpty(),
            )
        }
}
