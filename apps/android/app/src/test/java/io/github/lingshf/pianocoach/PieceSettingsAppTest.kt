package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.history.FileProfileStore
import io.github.lingshf.pianocoach.history.MemoryProfileStore
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import pianocoach.practice.PieceSettings
import pianocoach.practice.PieceSettingsFile
import pianocoach.practice.Section
import pianocoach.profile.ProfileList
import pianocoach.profile.Profiles
import pianocoach.score.HandSelection
import java.io.File

/** AN31: each profile keeps its practice settings of each piece across launches (R10.8, R14.7). */
@OptIn(ExperimentalCoroutinesApi::class)
class PieceSettingsAppTest {
    @get:Rule val tmp = TemporaryFolder()

    private val twinkle = fixtureScore("twinkle")
    private val cMajor = fixtureScore("c-major-scale")

    private fun backend(): ScoreBackend =
        object : ScoreBackend by ReadyBackend(twinkle) {
            override suspend fun listScores() = listOf(twinkle.info, cMajor.info)

            override suspend fun load(info: ScoreInfo): LoadedScore = if (info == cMajor.info) cMajor else twinkle

            override suspend fun load(
                info: ScoreInfo,
                fingering: io.github.lingshf.pianocoach.score.FingeringView,
            ) = load(info)
        }

    private fun TestScope.core(store: io.github.lingshf.pianocoach.history.ProfileStore) =
        AppCore(backgroundScope, backend(), SilentSynth(), MutableSharedFlow(), profileStore = store).also { runCurrent() }

    private fun AppCore.shown() =
        ui.value.let { PieceSettings(it.hands, it.section, it.tempoPercent, it.tempoLadder, it.chunks, it.handsInTurn, it.metronome) }

    @Test
    fun eachPiecesSettingsAreKeptAcrossALaunch() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val io = UnconfinedTestDispatcher(testScheduler)
            val first = core(FileProfileStore(dir, io))
            assertEquals(twinkle.info, first.ui.value.selected)
            first.setHands(HandSelection.LEFT)
            first.setSection(Section(1, 2))
            first.setTempoPercent(65)
            first.setTempoLadder(true)
            first.setHandsInTurn(true)
            first.setMetronome(true)
            runCurrent()
            val mine = PieceSettings(HandSelection.LEFT, Section(1, 2), 65, tempoLadder = true, handsInTurn = true, metronome = true)
            assertEquals(mine, first.shown())

            first.selectScore(cMajor.info)
            runCurrent()
            assertEquals("another piece opens with its own (default) settings, the metronome too (R14.7)", PieceSettings(), first.shown())
            first.setChunks(true)
            first.selectScore(twinkle.info)
            runCurrent()
            assertEquals(mine, first.shown())
            first.close()

            val second = core(FileProfileStore(dir, io))
            assertEquals(twinkle.info, second.ui.value.selected)
            assertEquals("restored after a new launch", mine, second.shown())
            assertEquals(HandSelection.BOTH, second.practiceHands())
            second.selectScore(cMajor.info)
            runCurrent()
            assertEquals(PieceSettings(chunks = true), second.shown())
            assertTrue(File(dir, "settings-${Profiles.DEFAULT_ID}.json").exists())
            second.close()
        }

    @Test
    fun eachProfileHasItsOwnSettingsOfAPiece() =
        runTest(UnconfinedTestDispatcher()) {
            var list = ProfileList(listOf(Profiles.legacyDefault()), null)
            list = Profiles.add(list, "k1", "Mia", "cat")
            val store = MemoryProfileStore(list = list)
            val core = core(store)
            core.selectProfile("p1")
            runCurrent()
            core.setMetronome(true)
            core.setHands(HandSelection.RIGHT)

            core.selectProfile("k1")
            runCurrent()
            assertEquals("Mia's own settings of the piece", PieceSettings(), core.shown())
            core.setTempoPercent(80)

            core.selectProfile("p1")
            runCurrent()
            assertEquals(PieceSettings(HandSelection.RIGHT, metronome = true), core.shown())
            core.selectProfile("k1")
            runCurrent()
            assertEquals(PieceSettings(tempoPercent = 80), core.shown())

            val piece = AppCore.historyId(twinkle.info)
            assertEquals(mapOf(piece to PieceSettings(HandSelection.RIGHT, metronome = true)), store.settings("p1").load())
            assertEquals(mapOf(piece to PieceSettings(tempoPercent = 80)), store.settings("k1").load())

            // Back to the defaults: nothing is kept for the piece. A deleted profile's settings go with it.
            core.setTempoPercent(100)
            runCurrent()
            assertEquals(emptyMap<String, PieceSettings>(), store.settings("k1").load())
            core.setMetronome(true)
            assertTrue(core.deleteProfile("k1"))
            runCurrent()
            assertFalse("k1" in store.settings)
            core.close()
        }

    @Test
    fun aSavedSectionThePieceNoLongerHasIsDropped() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val piece = AppCore.historyId(twinkle.info)
            File(dir, "settings-${Profiles.DEFAULT_ID}.json").writeText(
                PieceSettingsFile.encode(mapOf(piece to PieceSettings(HandSelection.LEFT, Section(90, 95), metronome = true))),
            )
            val core = core(FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler)))
            assertNull(core.ui.value.section)
            assertEquals(PieceSettings(HandSelection.LEFT, metronome = true), core.shown())
            core.close()
        }
}
