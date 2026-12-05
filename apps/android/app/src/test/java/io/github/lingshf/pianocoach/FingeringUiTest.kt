package io.github.lingshf.pianocoach

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.score.FingeringView
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScorePage
import io.github.lingshf.pianocoach.ui.Screen
import kotlinx.coroutines.ExperimentalCoroutinesApi
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import pianocoach.score.FingerMark
import pianocoach.score.FingeredNote
import java.io.File

/** AN26: a tapped note head opens the finger picker, and Settings turns fingering off. */
@OptIn(ExperimentalCoroutinesApi::class)
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class FingeringUiTest {
    @get:Rule val compose = createComposeRule()

    private val twinkle = fixtureScore("twinkle")
    private val svg = File(fixturesDir, "verovio/twinkle.page1.svg").readText()
    private val page = ScorePage.of(listOf(svg)).single()
    private val noteId =
        page.layout.noteHeads.keys
            .first()

    /** Knows every note on the page as the 2nd event's E4, so any head can be tapped. */
    private inner class FingeringBackend : ScoreBackend by ReadyBackend(twinkle, svg) {
        var view = FingeringView.OFF

        override suspend fun render(score: LoadedScore, widthDp: Int, heightDp: Int, scale: Int, fingering: FingeringView): List<ScorePage> {
            view = fingering
            return ScorePage.of(listOf(svg))
        }

        override suspend fun noteAt(score: LoadedScore, noteId: String, fingering: FingeringView) = FingeredNote(2, "E4", 3)
    }

    private fun tapNote() {
        val head = page.layout.noteHeads.getValue(noteId)
        compose.onNodeWithTag("score-page-0").performTouchInput {
            click(Offset((head.left + head.right) / 2 * width, (head.top + head.bottom) / 2 * height))
        }
    }

    @Test
    fun aTappedNoteTakesTheChosenFinger() {
        val backend = FingeringBackend()
        val rig = FakePianoRig(compose, backend).also { it.settle() }
        tapNote()
        rig.settle()
        compose.onNodeWithTag("fingerPicker").assertExists()
        compose.onNodeWithTag("fingerReset").assertIsNotEnabled()
        rig.shot("an26-finger-picker")
        compose.onNodeWithTag("finger-2").performClick()
        rig.settle()
        compose.onNodeWithTag("fingerPicker").assertDoesNotExist()
        assertEquals(mapOf(2 to FingerMark("E4", 2)), backend.view.marks)

        tapNote()
        rig.settle()
        compose.onNodeWithTag("fingerReset").assertIsEnabled().performClick()
        rig.settle()
        assertEquals(emptyMap<Int, FingerMark>(), backend.view.marks)
        rig.close()
    }

    @Test
    fun settingsTurnFingeringOff() {
        val backend = FingeringBackend()
        val rig = FakePianoRig(compose, backend, screen = Screen.SETTINGS).also { it.settle() }
        compose.onNodeWithTag("fingering-KEY_NOTES").performScrollTo().assertIsSelected()
        compose
            .onNodeWithTag("fingering-OFF")
            .performScrollTo()
            .assertIsNotSelected()
            .performClick()
        rig.settle()
        compose.onNodeWithTag("fingering-OFF").assertIsSelected()
        assertEquals(false, backend.view.show)
        rig.core.navigate(Screen.PRACTICE)
        rig.settle()
        tapNote()
        rig.settle()
        assertNull("no picker while fingering is hidden", rig.core.ui.value.fingerPick)
        rig.close()
    }
}
