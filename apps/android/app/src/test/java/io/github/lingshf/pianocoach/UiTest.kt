package io.github.lingshf.pianocoach

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertWidthIsAtLeast
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.test.ext.junit.runners.AndroidJUnit4
import com.caverock.androidsvg.SVG
import io.github.lingshf.pianocoach.ui.KeyboardLayout
import io.github.lingshf.pianocoach.ui.KidKeys
import io.github.lingshf.pianocoach.ui.PianoKeyboard
import io.github.lingshf.pianocoach.ui.ReportBody
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import pianocoach.practice.MeasureErrors
import pianocoach.practice.PassSummary
import pianocoach.practice.PracticeReport
import pianocoach.practice.WrongNote
import pianocoach.score.ExpectedEventBuilder
import java.io.File

@RunWith(AndroidJUnit4::class)
@Config(sdk = [34])
class UiTest {
    @get:Rule val compose = createComposeRule()
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun verovioSvgParsesAndCarriesTheNoteIdsUsedForHighlighting() {
        val text = File(fixtures, "verovio/twinkle.page1.svg").readText()
        val svg = SVG.getFromString(text)
        assertNotNull(svg.documentViewBox)
        val pitches = ExpectedEventBuilder.parsePitchMap(File(fixtures, "verovio/twinkle.pitches.json").readText())
        val firstId = pitches.keys.first()
        assertTrue("note $firstId in SVG", text.contains("id=\"$firstId\""))
        svg.renderToPicture(
            com.caverock.androidsvg
                .RenderOptions()
                .css(
                    io.github.lingshf.pianocoach.ui
                        .highlightCss(listOf(firstId), emptyList(), emptyList()),
                ),
        )
    }

    @Test
    fun reportShowsAccuracyMistakesAndWrongNotes() {
        val report =
            PracticeReport(
                totalEvents = 10,
                completedEvents = 10,
                firstTryEvents = 9,
                accuracy = 0.9,
                wrongNoteCount = 1,
                elapsedMs = 65_000,
                streak = 0,
                goalReached = false,
                finished = false,
                passes = listOf(PassSummary(1, false)),
                wrongNotes = listOf(WrongNote(1, 3, 2, 1.0, listOf(64), 65)),
                measureErrors = listOf(MeasureErrors(2, 1)),
            )
        compose.setContent { ReportBody(report) }
        compose.onNodeWithText("Accuracy 90% (9/10 first try)").assertIsDisplayed()
        compose.onNodeWithText("Measure 2: 1").assertIsDisplayed()
        compose.onNodeWithText("Pass 1, m.2 b.1: played F4, expected E4").assertIsDisplayed()
        compose.onNodeWithText("Practice time 1:05").assertIsDisplayed()
    }

    @Test
    fun onScreenKeyboardReportsPressAndRelease() {
        val keys = mutableListOf<Pair<Int, Boolean>>()
        compose.setContent {
            PianoKeyboard(
                60..71,
                emptySet(),
                emptySet(),
                null,
                { p, d -> keys += p to d },
                Modifier.fillMaxWidth().height(120.dp),
            )
        }
        compose.onNodeWithTag("keyboard").performTouchInput {
            down(
                androidx.compose.ui.geometry
                    .Offset(width / 14f, height - 5f),
            )
            up()
        }
        assertEquals(listOf(60 to true, 60 to false), keys)
    }

    /** M0 R4 on AN17: at the 840 dp wide layout every kid key is a 56 dp target, measured on the drawn keyboard. */
    @Test
    @Config(qualifiers = "w1280dp-h800dp-land-mdpi")
    fun kidKeysAreEach56DpTargetsAndScrollToTheExpectedNotes() {
        val keys = mutableListOf<Pair<Int, Boolean>>()
        var expected by mutableStateOf(setOf(60))
        val range = 36..96
        compose.setContent {
            Box(Modifier.width(840.dp)) {
                PianoKeyboard(range, expected, emptySet(), null, { p, d -> keys += p to d }, Modifier.fillMaxWidth().height(KidKeys.Height), kid = true)
            }
        }
        listOf("keyboardLower", "keyboardHigher").forEach {
            compose.onNodeWithTag(it).assertWidthIsAtLeast(56.dp).assertHeightIsAtLeast(56.dp)
        }
        val drawn = compose.onNodeWithTag("keyboard").fetchSemanticsNode()
        val dp = compose.density.density
        val size = Size(drawn.size.width / dp, drawn.size.height / dp)
        val layout = KeyboardLayout(range, size, KidKeys.BLACK_RATIO)
        assertTrue("white keys ${layout.whiteWidth} dp wide", layout.whiteWidth >= 56f)
        assertTrue("black keys ${layout.blackWidth} x ${layout.blackHeight} dp", layout.blackWidth >= 56f && layout.blackHeight >= 56f)
        assertTrue("white keys below the black ones ${size.height - layout.blackHeight} dp", size.height - layout.blackHeight >= 56f)

        // The keyboard is wider than the view and scrolls to the expected notes; C#7 sits at the top end.
        expected = setOf(94)
        compose.waitForIdle()
        val scrolled =
            compose
                .onNodeWithTag("keyboard")
                .fetchSemanticsNode()
                .positionInRoot.x / dp
        assertTrue("scrolled to the high notes ($scrolled dp)", scrolled < -1000f)
        // Touches are placed within the visible (clipped) part of the keyboard.
        val visibleLeft =
            compose
                .onNodeWithTag("keyboard")
                .fetchSemanticsNode()
                .boundsInRoot.left / dp
        compose.onNodeWithTag("keyboard").performTouchInput {
            down(Offset((layout.left(94) + layout.blackWidth / 2 + scrolled - visibleLeft) * density, 10f))
            up()
        }
        assertEquals(listOf(94 to true, 94 to false), keys)
    }
}
