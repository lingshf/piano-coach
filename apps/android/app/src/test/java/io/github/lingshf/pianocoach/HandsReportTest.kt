package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.score.HandSelection

@OptIn(ExperimentalCoroutinesApi::class)
class HandsReportTest {
    @Test
    fun reportHotspotRetainsBothHandsWhenTheSwitchWasTurnedOffDuringTheRun() =
        runTest(UnconfinedTestDispatcher()) {
            val score = fixtureScore("c-major-scale")
            val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 32)
            val core = AppCore(backgroundScope, ReadyBackend(score), SilentSynth(), keys)
            runCurrent()
            core.setHands(HandSelection.RIGHT)
            core.setGoal(1)
            core.setHandsInTurn(true)

            fun playCurrent() {
                core.practice.view.value!!.current.pitches.forEach {
                    check(keys.tryEmit(KeyEvent.Played(it, 90, 1000)))
                }
                runCurrent()
            }
            check(keys.tryEmit(KeyEvent.Played(20, 90, 1000)))
            runCurrent()
            playCurrent()
            core.setHandsInTurn(false)
            repeat(1000) {
                if (!core.practice.view.value!!
                        .finished
                ) {
                    playCurrent()
                }
            }
            assertTrue(
                core.ui.value.report!!
                    .goalReached,
            )
            assertEquals(
                HandSelection.BOTH,
                core.history.value
                    .single()
                    .hands,
            )
            assertNotNull(
                core.history.value
                    .single()
                    .handsInTurn,
            )
            assertTrue(core.reportHotspots().isNotEmpty())
            core.practiseWorstMeasures()
            assertEquals("R13.7 report action uses both hands, not the pending kept choice", HandSelection.BOTH, core.ui.value.hands)
        }
}
