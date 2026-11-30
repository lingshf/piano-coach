package io.github.lingshf.pianocoach

import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.getBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.ext.junit.runners.AndroidJUnit4
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.score.HandSelection
import java.io.File

/** AN25: the layout checks of docs/ux.md "Acceptance" on the practice screen. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class PracticeLayoutTest {
    @get:Rule val compose = createComposeRule()

    private val twinkle = fixtureScore("twinkle")

    private fun rig() = FakePianoRig(compose, ReadyBackend(twinkle, File(fixturesDir, "verovio/twinkle.page1.svg").readText())).also { it.settle() }

    /** The share of the window the score covers. */
    private fun scoreShare(): Float {
        val score = compose.onNodeWithTag("practiceScore").getBoundsInRoot()
        val root = compose.onRoot().getBoundsInRoot()
        return ((score.right - score.left).value * (score.bottom - score.top).value) / ((root.right - root.left).value * (root.bottom - root.top).value)
    }

    private fun persistentControls() =
        compose
            .onAllNodes(hasClickAction() and (hasAnyAncestor(hasTestTag("practiceTopBar")) or hasAnyAncestor(hasTestTag("practiceTransport"))))
            .fetchSemanticsNodes()
            .size

    @Test
    fun onATabletTheScoreKeepsThreeQuartersWithAPianoAndSixtyPercentWithTheKeyboard() {
        val rig = rig()
        assertTrue("at most 8 persistent controls, got ${persistentControls()}", persistentControls() <= 8)

        // No piano: the on-screen keyboard is shown and the score keeps at least 60 %.
        compose.onNodeWithTag("keyboard").assertExists()
        assertTrue("score ${scoreShare()} with the keyboard", scoreShare() >= 0.60f)
        rig.shot("an25-practice-tablet-keyboard")
        compose.onNodeWithTag("keyboardToggle").performClick()
        rig.settle()
        compose.onNodeWithTag("keyboard").assertDoesNotExist()
        assertTrue("one click hides the keyboard: score ${scoreShare()}", scoreShare() >= 0.75f)
        compose.onNodeWithTag("keyboardToggle").performClick()
        rig.settle()

        // A piano: the keyboard hides on its own and the score covers at least 75 %.
        rig.connect()
        compose.onNodeWithTag("keyboard").assertDoesNotExist()
        assertTrue("score ${scoreShare()} with a piano", scoreShare() >= 0.75f)
        assertTrue(persistentControls() <= 8)
        rig.shot("an25-practice-tablet-piano")
        rig.close()
    }

    @Test
    fun theSettingsChipPausesPracticeAndItsChangesShowInTheSummary() {
        val rig = rig()
        rig.connect()
        assertFalse(rig.view.paused)
        compose.onNodeWithTag("settingsChip").assertTextEquals("Both · Wait · All").performClick()
        rig.settle()
        assertTrue("opening the settings pauses practice", rig.view.paused)
        compose.onNodeWithTag("practiceSheet").assertExists()
        compose.onNodeWithTag("practice-hands-right").performScrollTo().performClick()
        rig.settle()
        assertEquals(HandSelection.RIGHT, rig.core.ui.value.hands)
        rig.closeSheet()
        compose.onNodeWithTag("practiceSheet").assertDoesNotExist()
        compose.onNodeWithTag("settingsChip").assertTextEquals("Right · Wait · All")
        rig.close()
    }

    @Test
    @Config(qualifiers = "w891dp-h411dp-land-xhdpi")
    fun aPhoneInLandscapeKeepsOneBarAndThreeQuartersForTheScore() {
        val rig = rig()
        rig.connect()
        compose.onNodeWithTag("practiceTransport").assertDoesNotExist()
        assertTrue("at most 8 persistent controls, got ${persistentControls()}", persistentControls() <= 8)
        assertTrue("score ${scoreShare()} on a phone in landscape", scoreShare() >= 0.75f)
        rig.shot("an25-practice-phone-landscape")
        rig.close()
    }

    @Test
    @Config(qualifiers = "w411dp-h891dp-port-xhdpi")
    fun aPhoneInPortraitHasBothBars() {
        val rig = rig()
        compose.onNodeWithTag("practiceTransport").assertExists()
        assertTrue(persistentControls() <= 8)
        rig.shot("an25-practice-phone")
        rig.close()
    }
}
