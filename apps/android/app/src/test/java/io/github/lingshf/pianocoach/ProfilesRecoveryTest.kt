package io.github.lingshf.pianocoach

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import io.github.lingshf.pianocoach.history.FileProfileStore
import io.github.lingshf.pianocoach.history.HistoryStore
import io.github.lingshf.pianocoach.history.MemoryHistoryStore
import io.github.lingshf.pianocoach.history.MemoryProfileStore
import io.github.lingshf.pianocoach.history.ProfileStore
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.AppCore
import io.github.lingshf.pianocoach.ui.KeyboardLayout
import io.github.lingshf.pianocoach.ui.KidKeys
import io.github.lingshf.pianocoach.ui.isBlackKey
import io.github.lingshf.pianocoach.ui.keyboardRangeFor
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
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
import java.io.IOException

/** M0 review of AN17 (R1–R3): recovery never loses a history, kept slots, and a failed cleanup is reported. */
@OptIn(ExperimentalCoroutinesApi::class)
class ProfilesRecoveryTest {
    @get:Rule val tmp = TemporaryFolder()

    private val info = ScoreInfo("two.musicxml", "Two notes")
    private val imported = ScoreInfo("mine.musicxml", "Mine", imported = true)
    private val score = EventsScore(info, listOf(ExpectedEvent(1, 1.0, listOf(60)), ExpectedEvent(2, 1.0, listOf(62))), fixtureScore("twinkle"))

    private fun entry(id: String) = HistoryEntry(id, AppCore.historyId(info), "t", HandSelection.BOTH, null, 1, 1, 1, true, 1.0, 0, 1, 1000)

    private fun twoProfiles() = Profiles.add(ProfileList(listOf(Profiles.legacyDefault()), null), "k1", "Test kid", "cat", ProfileMode.KID)

    private fun core(
        scope: TestScope,
        store: ProfileStore,
        backend: ScoreBackend = ReadyBackend(score),
    ) = AppCore(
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

    private fun finish(core: AppCore) {
        core.setGoal(1)
        for (pitch in listOf(60, 62)) {
            core.practice.onKey(KeyEvent.Played(pitch, 80, 0))
            core.practice.onKey(KeyEvent.Released(pitch, 0))
        }
    }

    private fun deletingBackend() =
        object : ScoreBackend by ReadyBackend(score) {
            override suspend fun deleteScore(info: ScoreInfo) {}
        }

    private class PendingFirstLoad(
        val base: FileProfileStore,
    ) : ProfileStore by base {
        val captured = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        private var first = true

        override fun history(id: String): HistoryStore {
            val store = base.history(id)
            if (id != Profiles.DEFAULT_ID) return store
            return object : HistoryStore by store {
                override suspend fun load(): List<HistoryEntry> {
                    val read = store.load()
                    if (first) {
                        first = false
                        captured.complete(Unit)
                        release.await()
                    }
                    return read
                }
            }
        }
    }

    @Test
    fun theKidKeyboardHitTargetsMeetThe56DpMinimum() {
        // Kid keys keep their size at any width (the keyboard scrolls); UiTest measures the drawn keyboard.
        val range = keyboardRangeFor(listOf(48, 72), 4)
        val whites = range.count { !isBlackKey(it) }
        val layout = KeyboardLayout(range, Size(KidKeys.WhiteWidth.value * whites, KidKeys.Height.value), KidKeys.BLACK_RATIO)
        val black = range.first(::isBlackKey)
        assertEquals(black, layout.keyAt(Offset(layout.left(black) + layout.blackWidth / 2, 10f)))
        assertTrue(
            "At the supported 840dp wide layout, white=${layout.whiteWidth}dp and black=${layout.blackWidth}dp are actual hit widths",
            layout.whiteWidth >= 56f && layout.blackWidth >= 56f,
        )
    }

    @Test
    fun recoveryKeepsSixRealProfilesWhenTheDefaultWasDeleted() =
        runTest {
            val dir = tmp.newFolder()
            val store = FileProfileStore(dir)
            var list = ProfileList(emptyList(), null)
            for (i in 1..6) {
                list = Profiles.add(list, "k$i", "Player $i", "cat", ProfileMode.ADULT)
                store.history("k$i").save(listOf(entry("session-$i")))
            }
            store.save(list)
            assertEquals(6, store.load().profiles.size)
            File(dir, "profiles.json").writeText("{not json")
            val rebuilt = store.load()
            store.load()
            assertEquals(
                "Recovery added ${rebuilt.profiles.map { it.id }} and the next load must not delete k6's valid history",
                1,
                store.history("k6").load().size,
            )
        }

    @Test
    fun aFailedRecoveryWriteDoesNotMakeTheNextStartDeleteOtherHistories() =
        runTest {
            val dir = tmp.newFolder()
            val store = FileProfileStore(dir)
            store.save(twoProfiles())
            store.history("p1").save(listOf(entry("adult")))
            store.history("k1").save(listOf(entry("kid")))
            File(dir, "profiles.json").writeText("{not json")
            val obstacle = File(dir, "profiles.json.tmp")
            assertTrue(obstacle.mkdir())
            var failure: IOException? = null
            try {
                store.load()
            } catch (e: IOException) {
                failure = e
            }
            assertNotNull("The temporary-file obstacle must actually fail the recovery write", failure)
            assertTrue(File(dir, "profiles.json.unreadable").exists())
            assertTrue(obstacle.delete())
            store.load()
            assertEquals("The missing list is an unfinished recovery, not proof k1 was deleted", 1, store.history("k1").load().size)
        }

    @Test
    fun switchingBackBeforeASaveFinishesDoesNotOverwriteTheFinishedPractice() =
        runTest(UnconfinedTestDispatcher()) {
            val disk = MemoryHistoryStore(listOf(entry("previous")))
            val saving = CompletableDeferred<Unit>()
            val release = CompletableDeferred<Unit>()
            var blockNext = false
            val delayed =
                object : HistoryStore by disk {
                    override suspend fun save(entries: List<HistoryEntry>) {
                        if (blockNext) {
                            blockNext = false
                            saving.complete(Unit)
                            release.await()
                        }
                        disk.save(entries)
                    }
                }
            val store = MemoryProfileStore(delayed, twoProfiles())
            val core = core(this, store)
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                blockNext = true
                finish(core)
                runCurrent()
                assertTrue(saving.isCompleted)
                assertEquals(2, core.history.value.size)
                core.selectProfile("k1")
                core.selectProfile("p1")
                runCurrent()
                release.complete(Unit)
                runCurrent()
                assertEquals("A fresh slot must not resave the old file over the pending finished practice", 2, disk.entries.size)
            } finally {
                release.complete(Unit)
                core.close()
            }
        }

    @Test
    fun deletingAnInactiveProfileRetiresItsStillLoadingSlot() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val base = FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler))
            base.save(twoProfiles())
            base.history("p1").save(listOf(entry("adult")))
            val store = PendingFirstLoad(base)
            val core = core(this, store)
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                assertTrue(store.captured.isCompleted)
                core.selectProfile("k1")
                runCurrent()
                openParent(core)
                assertTrue(core.deleteProfile("p1"))
                runCurrent()
                assertFalse(File(dir, "history-p1.json").exists())
                store.release.complete(Unit)
                runCurrent()
                assertFalse("The retired profile's late load must not recreate its deleted file", File(dir, "history-p1.json").exists())
            } finally {
                store.release.complete(Unit)
                core.close()
            }
        }

    @Test
    fun deletingAScoreAlsoInvalidatesAnInactiveProfilesPendingHistorySnapshot() =
        runTest(UnconfinedTestDispatcher()) {
            val dir = tmp.newFolder()
            val base = FileProfileStore(dir, UnconfinedTestDispatcher(testScheduler))
            base.save(twoProfiles())
            base.history("p1").save(listOf(entry("mine").copy(scoreId = AppCore.historyId(imported))))
            val store = PendingFirstLoad(base)
            val core = core(this, store, deletingBackend())
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                assertTrue(store.captured.isCompleted)
                core.selectProfile("k1")
                runCurrent()
                core.deleteScore(imported)
                runCurrent()
                assertEquals(0, base.history("p1").load().size)
                store.release.complete(Unit)
                runCurrent()
                assertEquals("The late snapshot must not put the deleted score's session back", 0, base.history("p1").load().size)
            } finally {
                store.release.complete(Unit)
                core.close()
            }
        }

    @Test
    fun aFailedOtherProfileHistoryCleanupIsReportedDuringScoreDeletion() =
        runTest(UnconfinedTestDispatcher()) {
            val mine = entry("mine").copy(scoreId = AppCore.historyId(imported))
            val disk = MemoryHistoryStore(listOf(mine))
            val failing =
                object : HistoryStore by disk {
                    override suspend fun save(entries: List<HistoryEntry>): Unit = throw IOException("reviewer: cleanup write failed")
                }
            val store = MemoryProfileStore(MemoryHistoryStore(listOf(mine)), twoProfiles())
            store.histories["k1"] = failing
            val core = core(this, store, deletingBackend())
            try {
                runCurrent()
                core.selectProfile("p1")
                runCurrent()
                core.deleteScore(imported)
                runCurrent()
                assertEquals(listOf(mine), disk.entries)
                assertNotNull(
                    "The deleted score still has readable history in k1; partial cleanup must not look successful",
                    core.ui.value.importError ?: core.ui.value.historyError ?: core.profiles.value.error,
                )
            } finally {
                core.close()
            }
        }
}
