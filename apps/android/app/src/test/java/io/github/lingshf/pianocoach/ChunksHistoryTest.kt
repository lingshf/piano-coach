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

/** R12.6: a chunked run is saved with the settings it started with, not edits pending for the next start. */
@OptIn(ExperimentalCoroutinesApi::class)
class ChunksHistoryTest {
    @Test
    fun finishingAfterDeferredEditsKeepsTheOriginalRunIdentity() =
        runTest(UnconfinedTestDispatcher()) {
            val score = fixtureScore("c-major-scale")
            val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 32)
            val core = AppCore(backgroundScope, ReadyBackend(score), SilentSynth(), keys)
            runCurrent()
            core.setHands(HandSelection.RIGHT)
            core.setGoal(3)
            core.setChunks(true)

            fun playCurrent() {
                core.practice.view.value!!.current.pitches.forEach {
                    check(keys.tryEmit(KeyEvent.Played(it, 90, 1000)))
                }
                runCurrent()
            }
            playCurrent()
            val active = core.practice.view.value!!
            core.setGoal(1)
            core.setHands(HandSelection.LEFT)
            core.setSection(Section(2, 2))
            assertEquals(active, core.practice.view.value)
            repeat(1000) {
                if (!core.practice.view.value!!
                        .finished
                ) {
                    playCurrent()
                }
            }
            assertTrue(
                core.practice.view.value!!
                    .finished,
            )
            assertTrue(
                core.ui.value.report!!
                    .goalReached,
            )
            val saved = core.history.value.single()
            assertEquals(
                "Pending settings must not relabel the finished run",
                listOf(HandSelection.RIGHT, null, 3),
                listOf(saved.hands, saved.section, saved.goal),
            )
        }
}
