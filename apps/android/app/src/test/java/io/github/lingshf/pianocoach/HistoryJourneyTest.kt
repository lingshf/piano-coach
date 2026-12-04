package io.github.lingshf.pianocoach

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.history.MemoryHistoryStore
import io.github.lingshf.pianocoach.input.FakePianoScripts
import io.github.lingshf.pianocoach.ui.AppCore
import io.github.lingshf.pianocoach.ui.Screen
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.practice.HistoryEntry
import pianocoach.practice.MeasureErrors
import pianocoach.practice.Section
import pianocoach.score.HandSelection
import java.io.File

/** AN10 on the real screen: sessions finished with the fake piano show up in the history. */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class HistoryJourneyTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun finishedSessionsAreListedWithTheBestPerSectionAndCanBeDeletedOrCleared() {
        val store = MemoryHistoryStore()
        val rig =
            FakePianoRig(
                compose,
                ReadyBackend(fixtureScore("twinkle"), File(fixturesDir, "verovio/twinkle.page1.svg").readText()),
                store,
            )
        rig.core.setSection(Section(1, 4))
        rig.core.setGoal(1)
        rig.settle()
        rig.connect()

        val events = rig.core.sectionEvents()
        // First session: one mistake, then a clean pass. Second session: clean at once.
        val first = FakePianoScripts.perform(events, wrongBefore = setOf(2))
        val clean = FakePianoScripts.perform(events, startMs = first.last().atMs + 1000)
        (first + clean).forEach(rig::send)
        rig.settle()
        compose.onNodeWithTag("reportClose").performClick()
        rig.core.restartPractice()
        rig.settle()
        FakePianoScripts.perform(events, startMs = clean.last().atMs + 1000).forEach(rig::send)
        rig.settle()
        compose.onNodeWithTag("reportClose").performClick()
        rig.settle()
        assertEquals(2, store.entries.size)
        val (newest, older) = store.entries
        assertEquals(1.0, newest.accuracy, 1e-9)
        assertEquals(1, older.wrongNotes)

        rig.menu("openHistory")
        compose.onNodeWithTag("history").assertIsDisplayed()
        compose.onNodeWithTag("best:m.1–4:BOTH").assertIsDisplayed()
        compose.onNodeWithText("100% best · 2 sessions").assertIsDisplayed()
        compose.onNodeWithTag("session:${newest.id}").assertIsDisplayed()
        compose.onNodeWithTag("session:${older.id}").performScrollTo().assertIsDisplayed()
        rig.shot("history-1-sessions")

        compose.onNodeWithTag("deleteSession:${newest.id}").performScrollTo().performClick()
        rig.settle()
        assertEquals(listOf(older.id), store.entries.map { it.id })
        compose.onNodeWithTag("session:${newest.id}").assertDoesNotExist()

        compose.onNodeWithTag("historyClearAll").performClick()
        compose.onNodeWithTag("historyClearConfirm").performClick()
        rig.settle()
        assertEquals(emptyList<Any>(), store.entries)
        compose.onNodeWithTag("historyEmpty").assertIsDisplayed()
        compose.onNodeWithTag("historyClearAll").assertIsNotEnabled()
        rig.shot("history-2-cleared")
        rig.close()
    }

    @Test
    fun historyListsThePiecesHotspotsAndPractisesThem() {
        val twinkle = fixtureScore("twinkle")
        val piece = AppCore.historyId(twinkle.info)

        fun entry(
            id: String,
            mistakes: List<MeasureErrors>,
        ) = HistoryEntry(id, piece, "twinkle", HandSelection.BOTH, null, 1, 1, 0, false, 0.9, 1, 1000, 1000, measureMistakes = mistakes)
        val store =
            MemoryHistoryStore(
                listOf(
                    entry("a", listOf(MeasureErrors(2, 2), MeasureErrors(4, 1))),
                    entry("b", listOf(MeasureErrors(4, 2))),
                ),
            )
        val rig = FakePianoRig(compose, ReadyBackend(twinkle, File(fixturesDir, "verovio/twinkle.page1.svg").readText()), store)
        rig.settle()

        rig.menu("openHistory")
        compose.onNodeWithTag("historyHotspots").assertTextEquals("m. 4 · 3, m. 2 · 2")
        rig.shot("an27-history-hotspots")
        compose.onNodeWithTag("historyPractiseHotspots").performClick()
        rig.settle()
        compose.onNodeWithTag("history").assertDoesNotExist()
        assertEquals(Section(1, 5), rig.core.ui.value.section)
        assertEquals(Screen.PRACTICE, rig.core.ui.value.screen)
        rig.close()
    }
}
