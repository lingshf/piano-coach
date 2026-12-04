package io.github.lingshf.pianocoach

import androidx.compose.ui.input.key.Key
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.pressKey
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.input.FakePianoScripts
import io.github.lingshf.pianocoach.ui.Screen
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.practice.Section
import pianocoach.score.HandSelection
import java.io.File

/** AN25 PR D: the docs/ux.md acceptance journey with the full-screen report and keyboard shortcuts. */
@OptIn(ExperimentalCoroutinesApi::class, ExperimentalTestApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class AcceptanceJourneyTest {
    @get:Rule val compose = createComposeRule()

    private fun rig() =
        FakePianoRig(
            compose,
            ReadyBackend(fixtureScore("twinkle"), File(fixturesDir, "verovio/twinkle.page1.svg").readText()),
            screen = Screen.HOME,
        ).also { it.settle() }

    private var clock = 0L

    /**
     * Plays the selected section until the goal of one clean pass is reached, after a pass with a
     * wrong note before event 2 if [mistake].
     */
    private fun FakePianoRig.playThrough(mistake: Boolean) {
        val events = core.sectionEvents()
        for (wrong in if (mistake) listOf(setOf(2), emptySet()) else listOf(emptySet())) {
            val steps = FakePianoScripts.perform(events, wrongBefore = wrong, startMs = clock + 1000)
            steps.forEach(::send)
            clock = steps.last().atMs
        }
        settle()
    }

    private fun key(k: Key) = compose.onNodeWithTag("practiceScreen").performKeyInput { pressKey(k) }

    @Test
    fun libraryToDetailToPracticeToReportAndBack() {
        val rig = rig()
        val asset =
            rig.core.ui.value.selected!!
                .asset
        rig.shot("an25d-home-light")
        compose.onNodeWithTag("nav-library").performClick()
        rig.settle()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("library-$asset"))
        compose.onNodeWithTag("library-$asset").performClick()
        rig.settle()
        compose.onNodeWithTag("detail-hands-right").performClick()
        compose.onNodeWithTag("detail-tempo-75").performClick()
        rig.core.setGoal(1)
        rig.settle()
        compose.onNodeWithTag("detail-start").performClick()
        rig.settle()
        compose.onNodeWithTag("practiceScreen").assertIsDisplayed()
        rig.connect()
        rig.core.setSection(Section(1, 4))
        rig.settle()

        compose.onNodeWithTag("settingsChip").performClick()
        rig.settle()
        assertTrue(
            "opening settings pauses practice",
            rig.core.practice.view.value!!
                .paused,
        )
        rig.closeSheet()
        rig.core.togglePause()
        rig.settle()

        rig.playThrough(mistake = true)
        compose.onNodeWithTag("report").assertIsDisplayed()
        compose.onNodeWithTag("worstMeasures").assertIsDisplayed()
        rig.shot("an25d-report-light")

        compose.onNodeWithTag("reportMeasures").performClick()
        rig.settle()
        assertNull(rig.core.ui.value.report)
        val worst = rig.core.ui.value.section!!
        assertTrue("the hotspot with one measure of context each side (R10.7)", worst.to - worst.from in 1..2)

        rig.playThrough(mistake = false)
        compose.onNodeWithTag("reportAgain").performClick()
        rig.settle()
        assertNull(rig.core.ui.value.report)
        assertEquals(Screen.PRACTICE, rig.core.ui.value.screen)

        rig.playThrough(mistake = false)
        assertNotNull(rig.core.ui.value.report)
        compose.onNodeWithTag("reportBack").performClick()
        rig.settle()
        assertEquals("Back returns to the detail practice was started from", Screen.DETAIL, rig.core.ui.value.screen)
        assertEquals(HandSelection.RIGHT, rig.core.ui.value.hands)
    }

    @Test
    fun keyboardShortcutsDriveThePracticeScreen() {
        val rig = rig()
        compose.onNodeWithTag("continue").performClick()
        rig.settle()
        rig.core.setSection(Section(1, 4))
        rig.settle()

        key(Key.H)
        rig.settle()
        assertEquals(HandSelection.RIGHT, rig.core.ui.value.hands)
        key(Key.RightBracket)
        rig.settle()
        assertEquals(Section(5, 8), rig.core.ui.value.section)
        key(Key.LeftBracket)
        rig.settle()
        assertEquals(Section(1, 4), rig.core.ui.value.section)
        key(Key.Spacebar)
        rig.settle()
        assertTrue(
            rig.core.practice.view.value!!
                .paused,
        )
        key(Key.R)
        rig.settle()
        assertFalse(
            "R restarts the run",
            rig.core.practice.view.value!!
                .paused,
        )
        key(Key.D)
        rig.settle()
        assertTrue(rig.core.ui.value.demoPlaying)
        key(Key.D)
        rig.settle()
        assertFalse(rig.core.ui.value.demoPlaying)
        key(Key.Escape)
        rig.settle()
        assertEquals(Screen.HOME, rig.core.ui.value.screen)
    }

    @Test
    @Config(qualifiers = "+night")
    fun theMainScreensInDarkMode() {
        val rig = rig()
        rig.shot("an25d-home-dark")
        rig.core.setGoal(1)
        compose.onNodeWithTag("continue").performClick()
        rig.settle()
        rig.connect()
        rig.core.setSection(Section(1, 2))
        rig.settle()
        rig.shot("an25d-practice-dark")
        rig.playThrough(mistake = true)
        compose.onNodeWithTag("report").assertIsDisplayed()
        rig.shot("an25d-report-dark")
        compose.onNodeWithTag("reportClose").performClick()
        rig.settle()
        assertEquals("the close button returns to the score", Screen.PRACTICE, rig.core.ui.value.screen)
        rig.core.navigate(Screen.SETTINGS)
        rig.settle()
        compose.onNodeWithTag("settings").assertIsDisplayed()
        rig.shot("an25d-settings-dark")
    }

    @Test
    @Config(qualifiers = "w891dp-h411dp-land-xhdpi")
    fun aPhoneInLandscapeShowsTheFullScreenReport() {
        val rig = rig()
        rig.core.setGoal(1)
        compose.onNodeWithTag("continue").performClick()
        rig.settle()
        rig.connect()
        rig.core.setSection(Section(1, 2))
        rig.settle()
        rig.playThrough(mistake = true)
        compose.onNodeWithTag("report").assertIsDisplayed()
        compose.onNodeWithTag("reportAgain").assertIsDisplayed()
        rig.shot("an25d-report-phone-land")
    }
}
