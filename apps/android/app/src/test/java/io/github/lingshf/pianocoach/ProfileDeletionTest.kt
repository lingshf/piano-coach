package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.history.FileProfileStore
import io.github.lingshf.pianocoach.history.MemoryProfileStore
import io.github.lingshf.pianocoach.history.ProfileStore
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import pianocoach.practice.HistoryEntry
import pianocoach.profile.ProfileList
import pianocoach.profile.ProfileMode
import pianocoach.profile.Profiles
import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection
import java.io.File
import java.io.IOException

/** From M0's PR52 review: a failed profile deletion and another profile's set-aside history. */
@OptIn(ExperimentalCoroutinesApi::class)
class ProfileDeletionTest {
    @get:Rule val tmp = TemporaryFolder()

    private val info = ScoreInfo("two.musicxml", "Two notes")
    private val imported = ScoreInfo("mine.musicxml", "Mine", imported = true)
    private val score = EventsScore(info, listOf(ExpectedEvent(1, 1.0, listOf(60)), ExpectedEvent(2, 1.0, listOf(62))), fixtureScore("twinkle"))

    private fun entry() = HistoryEntry("kid-session", AppCore.historyId(imported), "Mine", HandSelection.BOTH, null, 1, 1, 1, true, 1.0, 0, 1, 1000)

    private fun players() = Profiles.add(ProfileList(listOf(Profiles.legacyDefault()), null), "k1", "Test kid", "cat", ProfileMode.KID)

    private fun core(scope: TestScope, store: ProfileStore, backend: ScoreBackend = ReadyBackend(score)) =
        AppCore(
            scope.backgroundScope,
            backend,
            SilentSynth(),
            MutableSharedFlow(),
            PracticeController { 0L },
            clockMs = { 0L },
            profileStore = store,
        )

    private fun openParent(core: AppCore) {
        core.askParentGate()
        val gate = core.profiles.value.gate!!
        assertTrue(core.answerParentGate((gate.a + gate.b).toString()))
    }

    @Test
    fun aHistoryDeleteFailureKeepsThePlayerAvailable() =
        runTest(UnconfinedTestDispatcher()) {
            val base = MemoryProfileStore(list = players())
            base.history("k1").save(listOf(entry()))
            val failing =
                object : ProfileStore by base {
                    override suspend fun deleteHistory(id: String): Unit = throw IOException("reviewer: history delete failed")
                }
            val core = core(this, failing)
            try {
                runCurrent()
                core.selectProfile("k1")
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                openParent(core)
                assertTrue(core.deleteProfile("k1"))
                runCurrent()
                assertNotNull(core.profiles.value.error)
                assertTrue(base.load().profiles.any { it.id == "k1" })
                assertTrue(
                    "The delete failed and the saved player still exists, but its optimistic removal was not rolled back",
                    core.profiles.value.list!!
                        .profiles
                        .any { it.id == "k1" },
                )
                core.selectProfile("k1")
                runCurrent()
                assertEquals(listOf("kid-session"), core.history.value.map { it.id })
            } finally {
                core.close()
            }
        }

    @Test
    fun aRegistrySaveFailureDoesNotDestroyTheStillListedPlayersHistory() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val base = FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler))
            base.save(players())
            base.history("k1").save(listOf(entry()))
            val failing =
                object : ProfileStore by base {
                    override suspend fun save(list: ProfileList): Unit = throw IOException("reviewer: registry write failed")
                }
            val core = core(this, failing)
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                openParent(core)
                assertTrue(core.deleteProfile("k1"))
                runCurrent()
                assertTrue(
                    core.profiles.value.error!!
                        .contains("registry write failed"),
                )
                assertTrue(base.load().profiles.any { it.id == "k1" })
                assertTrue(
                    "The registry save failed, but the still-listed player's only physical history was already deleted",
                    File(dir, "history-k1.json").exists(),
                )
            } finally {
                core.close()
            }
        }

    @Test
    fun unreadableOtherProfileCleanupReportsItsRecoveryBeforeTheSignalIsLost() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val base = FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler))
            base.save(players())
            base.history("k1").save(listOf(entry()))
            File(dir, "history-k1.json").writeText("{not json")
            val backend =
                object : ScoreBackend by ReadyBackend(score) {
                    override suspend fun deleteScore(info: ScoreInfo) {}
                }
            val core = core(this, base, backend)
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                core.deleteScore(imported)
                runCurrent()
                assertTrue(File(dir, "history-k1.json.unreadable").exists())
                assertTrue(
                    core.ui.value.importError!!
                        .contains("Test kid"),
                )
                core.selectProfile("k1")
                runCurrent()
                assertTrue(
                    "Cleanup already consumed the set-aside signal; choosing that player later cannot report it again",
                    core.ui.value.historyError
                        ?.contains("history-k1.json.unreadable") == true,
                )
            } finally {
                core.close()
            }
        }

    @Test
    fun aDeletionQueuedBehindAFailedOneKeepsTheRestoredPlayerListed() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val base = FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler))
            base.save(Profiles.add(players(), "k2", "Second kid", "dog", ProfileMode.KID))
            base.history("k1").save(listOf(entry()))
            val gate = CompletableDeferred<Unit>()
            var saves = 0
            val failing =
                object : ProfileStore by base {
                    override suspend fun save(list: ProfileList) {
                        if (saves++ == 0) gate.await()
                        base.save(list)
                    }

                    override suspend fun deleteHistory(id: String) {
                        if (id == "k1") throw IOException("k1 delete failed")
                        base.deleteHistory(id)
                    }
                }
            val core = core(this, failing)
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                openParent(core)
                assertTrue(core.deleteProfile("k1"))
                runCurrent()
                assertTrue(core.deleteProfile("k2"))
                runCurrent()
                gate.complete(Unit)
                runCurrent()
                val ui =
                    core.profiles.value.list!!
                        .profiles
                        .map { it.id }
                val disk = base.load().profiles.map { it.id }
                assertEquals(listOf("p1", "k1"), ui)
                assertEquals(listOf("p1", "k1"), disk)
                assertTrue(File(dir, "history-k1.json").exists())
            } finally {
                core.close()
            }
        }
}
