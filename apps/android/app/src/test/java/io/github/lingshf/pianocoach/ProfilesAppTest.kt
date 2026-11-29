package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.history.FileHistoryStore
import io.github.lingshf.pianocoach.history.FileProfileStore
import io.github.lingshf.pianocoach.history.MemoryProfileStore
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.AppCore
import io.github.lingshf.pianocoach.ui.PracticeMode
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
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
import pianocoach.input.KeyEvent
import pianocoach.practice.HistoryEntry
import pianocoach.profile.ProfileList
import pianocoach.profile.ProfileMode
import pianocoach.profile.Profiles
import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection
import java.io.File

/** AN17 / D11: local profiles, each with its own history, behind a parent gate. */
@OptIn(ExperimentalCoroutinesApi::class)
class ProfilesAppTest {
    @get:Rule val tmp = TemporaryFolder()

    private val info = ScoreInfo("two.musicxml", "Two notes")
    private val score = EventsScore(info, listOf(ExpectedEvent(1, 1.0, listOf(60)), ExpectedEvent(2, 1.0, listOf(62))), fixtureScore("twinkle"))

    private fun entry(id: String) = HistoryEntry(id, AppCore.historyId(info), "t", HandSelection.BOTH, null, 1, 1, 1, true, 1.0, 0, 1, 1000)

    @Test
    fun theOldHistoryMovesIntoTheFirstProfileAndOrphansGo() =
        runTest {
            val dir = tmp.newFolder()
            FileHistoryStore(File(dir, "history.json")).save(listOf(entry("old")))
            File(dir, "history-gone.json").writeText("[]")
            val store = FileProfileStore(dir)

            val list = store.load()
            assertEquals(listOf(Profiles.legacyDefault()), list.profiles)
            assertFalse(File(dir, "history.json").exists())
            assertFalse(File(dir, "history-gone.json").exists())
            assertEquals(listOf("old"), store.history(Profiles.DEFAULT_ID).load().map { it.id })
            // Loading again changes nothing.
            assertEquals(list, FileProfileStore(dir).load())
            assertEquals(listOf("old"), store.history(Profiles.DEFAULT_ID).load().map { it.id })
        }

    @Test
    fun anUnreadableListIsSetAsideAndRebuiltFromTheHistoriesOnDisk() =
        runTest {
            val dir = tmp.newFolder()
            File(dir, "profiles.json").writeText("{not json")
            File(dir, "history-p1.json").writeText("[]")
            File(dir, "history-k2.json").writeText("[]")

            val list = FileProfileStore(dir).load()
            assertEquals(listOf("p1", "k2"), list.profiles.map { it.id })
            assertTrue(File(dir, "profiles.json.unreadable").exists())
            assertTrue(File(dir, "history-k2.json").exists())
        }

    private class Run(
        scope: kotlinx.coroutines.test.TestScope,
        val store: MemoryProfileStore,
        backend: ReadyBackend,
    ) {
        var now = 0L
        var nextId = 0
        val core =
            AppCore(
                scope.backgroundScope,
                backend,
                SilentSynth(),
                MutableSharedFlow(),
                PracticeController { now },
                clockMs = { now },
                profileStore = store,
                newProfileId = { "k${++nextId}" },
            )

        fun play(vararg pitches: Int) {
            pitches.forEach {
                now += 500
                core.practice.onKey(KeyEvent.Played(it, 80, now))
                core.practice.onKey(KeyEvent.Released(it, now + 100))
            }
        }

        fun openParentArea() {
            core.askParentGate()
            val gate = core.profiles.value.gate!!
            assertTrue(core.answerParentGate((gate.a + gate.b).toString()))
        }
    }

    @Test
    fun aKidProfilePractisesInWaitModeAndNeverSeesAnotherProfilesHistory() =
        runTest(UnconfinedTestDispatcher()) {
            val store = MemoryProfileStore()
            store.histories[Profiles.DEFAULT_ID] =
                io.github.lingshf.pianocoach.history
                    .MemoryHistoryStore(listOf(entry("adult")))
            val run = Run(this, store, ReadyBackend(score))
            runCurrent()
            // One profile: the app opens on it.
            assertEquals(
                Profiles.DEFAULT_ID,
                run.core.profiles.value.list!!
                    .activeId,
            )
            assertEquals(
                listOf("adult"),
                run.core.history.value
                    .map { it.id },
            )
            run.core.setMode(PracticeMode.TEMPO)

            // Adding needs the parent area.
            assertFalse(run.core.addProfile("Mia", "cat", ProfileMode.KID))
            run.openParentArea()
            assertTrue(run.core.addProfile("Mia", "cat", ProfileMode.KID))
            runCurrent()
            assertEquals(listOf("p1", "k1"), store.list.profiles.map { it.id })
            assertNull(store.list.activeId)

            run.core.selectProfile("k1")
            assertFalse(run.core.profiles.value.parentOpen)
            assertEquals(emptyList<HistoryEntry>(), run.core.history.value)
            assertEquals(PracticeMode.WAIT, run.core.ui.value.mode)
            assertEquals(1, run.core.ui.value.goal)
            run.play(60, 62)
            runCurrent()
            val report = run.core.ui.value.report!!
            assertTrue(report.finished)
            assertEquals(0, run.core.ui.value.bestBefore)
            assertEquals(
                listOf(3),
                run.core.history.value
                    .map { it.stars },
            )
            assertEquals(1, store.history("k1").load().size)
            assertEquals(listOf("adult"), store.history("p1").load().map { it.id })

            run.core.showProfilePicker()
            assertNull(
                run.core.profiles.value.list!!
                    .activeId,
            )
            assertEquals(emptyList<HistoryEntry>(), run.core.history.value)
            run.core.selectProfile("p1")
            assertEquals(
                listOf("adult"),
                run.core.history.value
                    .map { it.id },
            )
            run.core.close()
        }

    @Test
    fun aWrongGateAnswerAsksAgainAndDeletingAProfileRemovesItsHistory() =
        runTest(UnconfinedTestDispatcher()) {
            val store = MemoryProfileStore()
            val run = Run(this, store, ReadyBackend(score))
            runCurrent()
            run.core.askParentGate()
            val first = run.core.profiles.value.gate!!
            assertFalse(run.core.answerParentGate((first.a + first.b + 1).toString()))
            assertTrue(run.core.profiles.value.gateFailed)
            assertFalse(run.core.profiles.value.parentOpen)
            run.core.cancelParentGate()

            run.openParentArea()
            run.core.addProfile("Mia", "cat", ProfileMode.KID)
            run.core.selectProfile("k1")
            run.play(60, 62)
            runCurrent()
            assertEquals(1, store.history("k1").load().size)

            run.openParentArea()
            assertTrue(run.core.deleteProfile("k1"))
            runCurrent()
            assertEquals(listOf("p1"), store.list.profiles.map { it.id })
            assertFalse("k1" in store.histories)
            assertNull(
                run.core.profiles.value.list!!
                    .activeId,
            )
            assertEquals(emptyList<HistoryEntry>(), run.core.history.value)
            run.core.close()
        }

    /** AN18: the zoom engraves the score at a scaled Verovio scale and is each profile's own. */
    @Test
    fun theZoomReEngravesTheScoreAndIsKeptPerProfile() =
        runTest(UnconfinedTestDispatcher()) {
            val scales = mutableListOf<Int>()
            val ready = ReadyBackend(score)
            val backend =
                object : io.github.lingshf.pianocoach.score.ScoreBackend by ready {
                    override suspend fun render(
                        score: io.github.lingshf.pianocoach.score.LoadedScore,
                        widthDp: Int,
                        heightDp: Int,
                        scale: Int,
                    ) = ready.render(score, widthDp, heightDp, scale).also { scales += scale }
                }
            var list = ProfileList(listOf(Profiles.legacyDefault()), null)
            list = Profiles.add(list, "k1", "Mia", "cat", ProfileMode.KID)
            val store = MemoryProfileStore(list = list)
            val core = AppCore(backgroundScope, backend, SilentSynth(), MutableSharedFlow(), profileStore = store)
            runCurrent()
            core.selectProfile("p1")
            core.setViewport(800, 600, 42)
            runCurrent()
            assertEquals(100, core.ui.value.zoom)
            assertEquals(42, scales.last())

            core.pauseFollow()
            core.setZoom(200)
            runCurrent()
            assertEquals("engraved again at twice the size, reflowed to the width", 84, scales.last())
            assertTrue("the current measure is followed into view", core.ui.value.following)
            assertEquals(listOf(200, 100), store.list.profiles.map { it.zoom })
            core.setZoom(10)
            runCurrent()
            assertEquals(50, core.ui.value.zoom)
            assertEquals(21, scales.last())

            core.selectProfile("k1")
            runCurrent()
            assertEquals("Mia's own zoom", 100, core.ui.value.zoom)
            assertEquals(42, scales.last())
            core.selectProfile("p1")
            runCurrent()
            assertEquals(50, core.ui.value.zoom)
            val renders = scales.size
            core.setViewport(800, 600, 42)
            runCurrent()
            assertEquals("the same size and zoom is not engraved again", renders, scales.size)
            core.close()
        }

    @Test
    fun withSeveralProfilesTheAppOpensOnThePicker() =
        runTest(UnconfinedTestDispatcher()) {
            var list = ProfileList(listOf(Profiles.legacyDefault()), null)
            list = Profiles.add(list, "k1", "Mia", "cat", ProfileMode.KID)
            val run = Run(this, MemoryProfileStore(list = list), ReadyBackend(score))
            runCurrent()
            assertNull(
                run.core.profiles.value.list!!
                    .activeId,
            )
            assertFalse(run.core.profiles.value.loading)
            run.core.close()
        }

    @Test
    fun removingAnImportedScoreRemovesItsSessionsFromEveryProfile() =
        runTest(UnconfinedTestDispatcher()) {
            val imported = ScoreInfo("mine.musicxml", "Mine", imported = true)
            val mine = entry("m").copy(scoreId = AppCore.historyId(imported))
            var list = ProfileList(listOf(Profiles.legacyDefault()), null)
            list = Profiles.add(list, "k1", "Mia", "cat", ProfileMode.KID)
            val store = MemoryProfileStore(list = list)
            store.histories["p1"] =
                io.github.lingshf.pianocoach.history
                    .MemoryHistoryStore(listOf(mine, entry("kept")))
            store.histories["k1"] =
                io.github.lingshf.pianocoach.history
                    .MemoryHistoryStore(listOf(mine))
            val backend =
                object : io.github.lingshf.pianocoach.score.ScoreBackend by ReadyBackend(score) {
                    override suspend fun listScores() = listOf(info)

                    override suspend fun deleteScore(info: ScoreInfo) {}
                }
            val core = AppCore(backgroundScope, backend, SilentSynth(), MutableSharedFlow(), profileStore = store)
            runCurrent()
            core.selectProfile("p1")
            runCurrent()
            core.deleteScore(imported)
            runCurrent()
            assertEquals(listOf("kept"), store.history("p1").load().map { it.id })
            assertEquals(emptyList<HistoryEntry>(), store.history("k1").load())
            core.close()
        }
}
