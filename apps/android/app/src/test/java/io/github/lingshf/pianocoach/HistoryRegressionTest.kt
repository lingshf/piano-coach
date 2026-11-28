package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.history.FileHistoryStore
import io.github.lingshf.pianocoach.history.HistoryStore
import io.github.lingshf.pianocoach.history.MemoryHistoryStore
import io.github.lingshf.pianocoach.history.UnreadableHistoryException
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import pianocoach.practice.HistoryEntry
import pianocoach.score.HandSelection
import java.io.File

/** Regressions found in review of AN10 (M0). */
@OptIn(ExperimentalCoroutinesApi::class)
class HistoryRegressionTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test
    fun deletingAnImportedScoreBeforeHistoryLoadsDoesNotRestoreItsHistory() =
        runTest(UnconfinedTestDispatcher()) {
            val imported = ScoreInfo("mine.musicxml", "Mine", imported = true)
            val old = HistoryEntry("old", AppCore.historyId(imported), "Mine", HandSelection.BOTH, null, 1, 1, 1, true, 1.0, 0, 1, 1000)
            val memory = MemoryHistoryStore(listOf(old))
            val gate = CompletableDeferred<Unit>()
            val store =
                object : HistoryStore {
                    override suspend fun load(): List<HistoryEntry> {
                        gate.await()
                        return memory.load()
                    }

                    override suspend fun save(entries: List<HistoryEntry>) = memory.save(entries)
                }
            val score = fixtureScore("twinkle")
            var deleted = false
            val backend =
                object : ScoreBackend by ReadyBackend(score) {
                    override suspend fun listScores() = listOf(score.info)

                    override suspend fun deleteScore(info: ScoreInfo) {
                        deleted = true
                    }
                }
            val core = AppCore(backgroundScope, backend, SilentSynth(), MutableSharedFlow(), historyStore = store)
            core.deleteScore(imported)
            runCurrent()
            assertTrue(deleted)
            gate.complete(Unit)
            runCurrent()
            assertTrue("Deleted score history returned after the startup read", core.history.value.none { it.scoreId == old.scoreId })
            assertTrue(memory.entries.none { it.scoreId == old.scoreId })
            core.close()
        }

    @Test
    fun aSecondCorruptFileDoesNotDeleteTheFirstRecoveryCopy() =
        runTest {
            val file = File(tmp.root, "history.json").apply { writeText("{second corrupt history") }
            val first = File(tmp.root, "history.json.unreadable").apply { writeText("{first corrupt history") }
            try {
                FileHistoryStore(file).load()
            } catch (_: UnreadableHistoryException) {
                // Recovery is expected, but the previously preserved bytes must survive it.
            }
            assertEquals("{first corrupt history", first.readText())
        }
}
