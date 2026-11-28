package io.github.lingshf.pianocoach

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import io.github.lingshf.pianocoach.playback.DemoSchedule
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.ui.KeyboardLayout
import io.github.lingshf.pianocoach.ui.highlightCss
import io.github.lingshf.pianocoach.ui.keyboardRangeFor
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.practice.NoteResult
import pianocoach.score.ExpectedEventBuilder
import pianocoach.score.HandSelection
import java.io.File

class AppLogicTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val scores = listOf("c-major-scale", "minuet-in-g", "ode-to-joy", "twinkle")

    private fun load(name: String) =
        Triple(
            ExpectedEventBuilder.parseTimemap(File(fixtures, "verovio/$name.timemap.json").readText()),
            ExpectedEventBuilder.parseMei(File(fixtures, "verovio/$name.mei").readText()),
            ExpectedEventBuilder.parsePitchMap(File(fixtures, "verovio/$name.pitches.json").readText()),
        )

    @Test
    fun demoStrikesExactlyTheExpectedEventsForEveryHandSelection() {
        for (name in scores) {
            for (hands in HandSelection.entries) {
                val (timemap, mei, pitches) = load(name)
                val expected = ExpectedEventBuilder.build(timemap, mei, hands, pitches::get).map { it.pitches.sorted() }
                val steps = DemoSchedule.build(timemap, mei, pitches, hands)
                val struck = steps.filter { it.on.isNotEmpty() }.map { it.on.sorted() }
                assertEquals("$name $hands", expected, struck)
                assertTrue("$name $hands ends silent", steps.last().sounding.isEmpty())
            }
        }
    }

    @Test
    fun demoTempoAndSectionScaleTheSchedule() {
        val (timemap, mei, pitches) = load("ode-to-joy")
        val normal = DemoSchedule.build(timemap, mei, pitches, HandSelection.BOTH)
        val slow = DemoSchedule.build(timemap, mei, pitches, HandSelection.BOTH, tempoFactor = 0.5)
        assertTrue(kotlin.math.abs(normal.last().atMs * 2 - slow.last().atMs) <= 2)
        val section = DemoSchedule.build(timemap, mei, pitches, HandSelection.BOTH, fromMeasure = 2, toMeasure = 3)
        assertEquals(0L, section.first().atMs)
        val ids = section.flatMap { it.sounding }.toSet()
        assertTrue(ids.all { mei.notes.getValue(it).measureNumber in 2..3 })
    }

    @Test
    fun midiAndOnScreenKeysShareOnePracticePathAndReleasesAreNotGraded() {
        val (timemap, mei, pitches) = load("c-major-scale")
        val events = ExpectedEventBuilder.build(timemap, mei, HandSelection.RIGHT, pitches::get)
        val c = PracticeController(clockMs = { 1000 })
        c.start(events, null, 3)
        val first = events[0].pitches.single()
        assertNull(c.onKey(KeyEvent.Released(first, 10)))
        assertEquals(0, c.view.value!!.cursor)
        assertEquals(NoteResult.WRONG, c.onKey(KeyEvent.Played(first + 1, 90, 20)))
        assertEquals(NoteResult.EVENT_COMPLETED, c.onKey(KeyEvent.Played(first, 90, 30)))
        assertEquals(1, c.view.value!!.cursor)
        assertEquals(2L, c.view.value!!.feedbackSeq)
        c.pause()
        assertEquals(NoteResult.IGNORED, c.onKey(KeyEvent.Played(events[1].pitches.single(), 90, 40)))
        assertEquals(1, c.report()!!.wrongNoteCount)
    }

    @Test
    fun keyboardHitTestPrefersBlackKeysInTheirUpperArea() {
        val layout = KeyboardLayout(60..72, Size(800f, 200f))
        val w = layout.whiteWidth
        assertEquals(60, layout.keyAt(Offset(w * 0.3f, 190f)))
        assertEquals(61, layout.keyAt(Offset(w, 50f)))
        assertEquals(60, layout.keyAt(Offset(w * 0.9f, 190f)))
        assertEquals(72, layout.keyAt(Offset(799f, 100f)))
        assertNull(layout.keyAt(Offset(-1f, 10f)))
    }

    @Test
    fun keyboardRangeCoversThePiece() {
        val r = keyboardRangeFor(listOf(43, 79), 2)
        assertTrue(43 in r && 79 in r && r.first % 12 == 0)
        assertEquals(24, keyboardRangeFor(listOf(62, 64), 2).let { it.last - it.first })
    }

    @Test
    fun highlightCssTargetsNoteIdsAndChildren() {
        val css = highlightCss(listOf("n1"), listOf("n2"), emptyList())
        assertTrue(css.contains("#n1, #n1 *"))
        assertTrue(css.contains("#n2, #n2 *"))
    }
}
