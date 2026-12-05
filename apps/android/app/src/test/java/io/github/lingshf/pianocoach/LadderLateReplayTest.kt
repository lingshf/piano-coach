package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.history.MemoryHistoryStore
import io.github.lingshf.pianocoach.ui.AppCore
import io.github.lingshf.pianocoach.ui.PracticeMode
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.practice.HistoryEntry
import pianocoach.practice.LadderRecord
import pianocoach.practice.LadderStep
import pianocoach.score.HandSelection

/** M0's #171 regressions: every late note of a pass regrades it, however the ladder has moved since. */
@OptIn(ExperimentalCoroutinesApi::class)
class LadderLateReplayTest {
    private val score = fixtureScore("c-major-scale")

    private class Run(val core: AppCore, val keys: MutableSharedFlow<KeyEvent>)

    private fun TestScope.ready(step: Int = 1): Run {
        val entries =
            if (step == 1) {
                emptyList()
            } else {
                listOf(
                    HistoryEntry(
                        "seed",
                        AppCore.historyId(score.info),
                        "Scale",
                        HandSelection.BOTH,
                        null,
                        0,
                        1,
                        0,
                        false,
                        1.0,
                        0,
                        1,
                        1000,
                        tempoPercent = 100,
                        ladder = LadderRecord(100, listOf(LadderStep(step, 100, 1, 0)), null, false, step),
                    ),
                )
            }
        val keys = MutableSharedFlow<KeyEvent>(extraBufferCapacity = 64)
        val core =
            AppCore(
                backgroundScope,
                ReadyBackend(score),
                SilentSynth(),
                keys,
                clockMs = { testScheduler.currentTime + 1000 },
                historyStore = MemoryHistoryStore(entries),
            )
        runCurrent()
        core.setMode(PracticeMode.TEMPO)
        core.setTempoLadder(true)
        core.startTempo()
        return Run(core, keys)
    }

    private fun TestScope.playNext(run: Run) {
        val view = run.core.tempo.view.value!!
        advanceTimeBy((view.nextDueMs!! - view.songMs).toLong().coerceAtLeast(0))
        runCurrent()
        view.nextEvent!!.pitches.forEach {
            check(run.keys.tryEmit(KeyEvent.Played(it, 90, testScheduler.currentTime + 1000)))
        }
        runCurrent()
    }

    private fun TestScope.finishPass(run: Run) {
        val pass =
            run.core.ui.value.ladder!!
                .pass
        while (run.core.ui.value.ladder
                ?.pass == pass
        ) {
            playNext(run)
        }
    }

    private fun TestScope.lateCorrectNoteThenEarlierWrongNote(run: Run) {
        finishPass(run)
        val start = run.core.tempo.view.value!!
        val earlierWrongStamp = testScheduler.currentTime + 1000 + (start.nextDueMs!! - start.songMs).toLong() - 1
        while (run.core.tempo.view.value!!
                .next!! < run.core.tempo.view.value!!
                .totalEvents - 1
        ) {
            playNext(run)
        }
        val last = run.core.tempo.view.value!!
        val delta = (last.nextDueMs!! - last.songMs).toLong()
        val stamp = testScheduler.currentTime + 1000 + delta
        advanceTimeBy(delta + 270)
        runCurrent()
        assertEquals(
            3,
            run.core.ui.value.ladder!!
                .pass,
        )
        last.nextEvent!!.pitches.forEach { check(run.keys.tryEmit(KeyEvent.Played(it, 90, stamp))) }
        runCurrent()
        val corrected =
            run.core.history.value
                .single { it.id != "seed" }
        assertEquals(2, corrected.cleanPasses)
        check(run.keys.tryEmit(KeyEvent.Played(1, 90, earlierWrongStamp)))
        runCurrent()
    }

    @Test
    fun anotherLateNoteStillRegradesTheSamePassAfterItsMoveChanges() =
        runTest(UnconfinedTestDispatcher()) {
            val run = ready()
            lateCorrectNoteThenEarlierWrongNote(run)
            val entry =
                run.core.history.value
                    .single { it.id != "seed" }
            assertEquals("the earlier wrong note makes pass 2 unclean", 1, entry.cleanPasses)
            assertEquals(1, entry.wrongNotes)
            assertEquals(1, entry.ladder!!.endStep)
            assertEquals(
                1,
                run.core.ui.value.ladder!!
                    .step,
            )
        }

    @Test
    fun anotherLateNoteCanUndoCompletionAfterThePreviousRegradeCompletedTheLadder() =
        runTest(UnconfinedTestDispatcher()) {
            val run = ready(5)
            lateCorrectNoteThenEarlierWrongNote(run)
            val entry =
                run.core.history.value
                    .single { it.id != "seed" }
            assertEquals("the earlier wrong note makes pass 2 unclean", 1, entry.cleanPasses)
            assertFalse(entry.ladder!!.complete)
            assertEquals(null, run.core.ui.value.ladderReport)
            assertEquals(
                3,
                run.core.ui.value.ladder!!
                    .pass,
            )
        }

    @Test
    fun lateWrongNoteCanReopenANaturallyCompletedLadder() =
        runTest(UnconfinedTestDispatcher()) {
            val run = ready(5)
            finishPass(run)
            val start = run.core.tempo.view.value!!
            val wrongStamp = testScheduler.currentTime + 1000 + (start.nextDueMs!! - start.songMs).toLong() - 1
            finishPass(run)
            assertTrue(
                run.core.ui.value.ladderReport!!
                    .record.complete,
            )
            check(run.keys.tryEmit(KeyEvent.Played(1, 90, wrongStamp)))
            runCurrent()
            val entry =
                run.core.history.value
                    .single { it.id != "seed" }
            assertEquals(1, entry.cleanPasses)
            assertFalse(entry.ladder!!.complete)
            assertEquals(
                3,
                run.core.ui.value.ladder!!
                    .pass,
            )
        }
}
