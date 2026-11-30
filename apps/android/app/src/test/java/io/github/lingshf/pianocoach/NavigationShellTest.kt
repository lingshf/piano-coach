package io.github.lingshf.pianocoach

import androidx.compose.ui.test.assertContentDescriptionContains
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.ui.Screen
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.score.HandSelection
import java.io.File

/** AN25: the navigation shell of docs/ux.md on the real screen, a rail on tablets and a bottom bar on phones. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class NavigationShellTest {
    @get:Rule val compose = createComposeRule()

    private val twinkle = fixtureScore("twinkle")

    private fun rig() =
        FakePianoRig(compose, ReadyBackend(twinkle, File(fixturesDir, "verovio/twinkle.page1.svg").readText()), screen = Screen.HOME).also {
            it.settle()
        }

    @Test
    fun aTabletNavigatesWithARailAndContinuesThePieceInOneTap() {
        val rig = rig()
        compose.onNodeWithTag("navRail").assertIsDisplayed()
        compose.onNodeWithTag("home").assertIsDisplayed()
        assertTrue("no bottom bar on a tablet", compose.onAllNodesWithTagCount("navBar") == 0)
        rig.shot("an25-home-tablet")

        compose.onNodeWithTag("continue").performClick()
        rig.settle()
        compose.onNodeWithTag("practiceScreen").assertIsDisplayed()
        compose.onNodeWithTag("score").assertIsDisplayed()
        rig.shot("an25-practice-tablet")
        compose.onNodeWithTag("back").performClick()
        rig.settle()
        assertEquals(Screen.HOME, rig.core.ui.value.screen)

        compose.onNodeWithTag("nav-library").performClick()
        rig.settle()
        compose.onNodeWithTag("library").assertIsDisplayed()
        rig.shot("an25-library-tablet")
        compose.onNodeWithTag("nav-history").performClick()
        rig.settle()
        compose.onNodeWithTag("historyOverview").assertIsDisplayed()
    }

    @Test
    fun aLibraryPieceOpensItsDetailWhereSettingsAreChosenBeforeStarting() {
        val rig = rig()
        val asset =
            rig.core.ui.value.selected!!
                .asset
        compose.onNodeWithTag("nav-library").performClick()
        rig.settle()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("library-$asset"))
        compose.onNodeWithTag("library-$asset").performClick()
        rig.settle()
        compose.onNodeWithTag("detailScreen").assertIsDisplayed()
        compose.onNodeWithTag("detail-facts").assertIsDisplayed()
        compose.onNodeWithTag("practiceSettings").assertIsDisplayed()
        compose.onNodeWithTag("detail-hands-right").performClick()
        compose.onNodeWithTag("detail-tempo-75").performClick()
        rig.settle()
        assertEquals(HandSelection.RIGHT, rig.core.ui.value.hands)
        assertEquals(75, rig.core.ui.value.tempoPercent)
        rig.shot("an25-detail-tablet")

        compose.onNodeWithTag("detail-start").performClick()
        rig.settle()
        compose.onNodeWithTag("practiceScreen").assertIsDisplayed()
        compose.onNodeWithTag("back").performClick()
        rig.settle()
        compose.onNodeWithTag("detailScreen").assertIsDisplayed()
        compose.onNodeWithTag("detail-back").performClick()
        rig.settle()
        assertEquals(Screen.LIBRARY, rig.core.ui.value.screen)
    }

    @Test
    fun thePianoIsPickedInSettingsAndTheStatusPillShowsIt() {
        val rig = rig()
        compose.onNodeWithTag("pianoStatus").assertContentDescriptionContains("Piano: No piano")
        compose.onNodeWithTag("openSettings").performClick()
        rig.settle()
        compose.onNodeWithTag("settings").assertIsDisplayed()
        rig.connect()
        compose.onNodeWithTag("pianoStatus").assertContentDescriptionContains("Piano: ${rig.piano.name}")
        rig.shot("an25-settings-tablet")

        compose.onNodeWithTag("pianoStatus").performClick()
        compose.onNodeWithTag("pianoDisconnect").performClick()
        rig.settle()
        compose.onNodeWithTag("pianoStatus").assertContentDescriptionContains("Piano: No piano")
    }

    @Test
    @Config(qualifiers = "w411dp-h891dp-port-xhdpi")
    fun aPhoneNavigatesWithABottomBar() {
        val rig = rig()
        compose.onNodeWithTag("navBar").assertIsDisplayed()
        assertTrue("no rail on a phone", compose.onAllNodesWithTagCount("navRail") == 0)
        rig.shot("an25-home-phone")
        compose.onNodeWithTag("nav-settings").performClick()
        rig.settle()
        compose.onNodeWithTag("settings").assertIsDisplayed()
        rig.shot("an25-settings-phone")

        val asset =
            rig.core.ui.value.selected!!
                .asset
        compose.onNodeWithTag("nav-library").performClick()
        rig.settle()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("library-$asset"))
        compose.onNodeWithTag("library-$asset").performClick()
        rig.settle()
        compose.onNodeWithTag("detailScreen").assertIsDisplayed()
        compose.onNodeWithTag("detail-mode-tempo").performScrollTo().performClick()
        compose.onNodeWithTag("detail-more-settings").performScrollTo().performClick()
        rig.settle()
        compose.onNodeWithTag("detail-metronome").performScrollTo().assertIsDisplayed()
        assertEquals(Screen.DETAIL, rig.core.ui.value.screen)
        rig.shot("an25-detail-phone")
    }

    private fun androidx.compose.ui.test.junit4.ComposeContentTestRule.onAllNodesWithTagCount(tag: String) =
        onAllNodes(
            androidx.compose.ui.test
                .hasTestTag(tag),
        ).fetchSemanticsNodes().size
}
