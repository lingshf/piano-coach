package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.ui.ScoreFollow
import io.github.lingshf.pianocoach.ui.Span
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.score.Box
import pianocoach.score.PageLayout
import pianocoach.score.SystemLayout

/** AN15: where the score view scrolls to keep the current measure and the next system in view. */
class ScoreFollowTest {
    private fun system(top: Float, vararg measures: String) =
        SystemLayout(Box(0f, top, 1f, top + 0.2f), measures.associateWith { Box(0f, top, 1f, top + 0.2f) }, top - 0.05f, top + 0.3f)

    // Two pages, each 1000 px high at 500 px wide, with systems at 10 % and 60 % of the page; a slur
    // reaches 5 % above each system's staves and a pedal mark 10 % below them.
    private val pages =
        listOf(
            PageLayout(0.5f, listOf(system(0.1f, "a", "b"), system(0.6f, "c"))),
            PageLayout(0.5f, listOf(system(0.1f, "d"), system(0.6f, "e"))),
        )

    @Test
    fun spansAreTheMeasuresSystemAndTheNextAcrossPages() {
        val (current, next) = ScoreFollow.spans(pages, "c", 500f)!!
        assertSpan("all that is drawn for the system", Span(550f, 900f), current)
        assertSpan("the next system is on the next page", Span(1050f, 1400f), next)
        val (last, afterLast) = ScoreFollow.spans(pages, "e", 500f)!!
        assertEquals("the last system has no next one", last, afterLast)
        assertNull(ScoreFollow.spans(pages, "missing", 500f))
    }

    @Test
    fun scrollsOnlyWhenTheCurrentOrNextSystemIsOutOfView() {
        val (a, b) = ScoreFollow.spans(pages, "a", 500f)!!
        assertNull("both in view", ScoreFollow.target(0, 901, a, b))

        val (c, d) = ScoreFollow.spans(pages, "c", 500f)!!
        assertEquals("the next system is cut off: turn to the current one", c.top.toInt(), ScoreFollow.target(0, 900, c, d))
        assertNull("after the turn both are in view", ScoreFollow.target(c.top.toInt(), 900, c, d))

        // Back to a section start above the view.
        assertEquals(a.top.toInt(), ScoreFollow.target(c.top.toInt(), 900, a, b))
        // A view too small for two systems still shows the current one from its top.
        assertEquals(c.top.toInt(), ScoreFollow.target(0, 300, c, d))
        assertTrue(ScoreFollow.target(2000, 300, a, b)!! >= 0)
        // A margin keeps the system's slurs clear of the view's top edge.
        assertEquals(c.top.toInt() - 8, ScoreFollow.target(0, 400, c, d, margin = 8f))
        // M0 #49: a system exactly as high as the view is shown whole; the margin gives way.
        assertEquals(100, ScoreFollow.target(0, 100, Span(100f, 200f), Span(240f, 300f), margin = 8f))
        assertEquals(96, ScoreFollow.target(0, 104, Span(100f, 200f), Span(240f, 300f), margin = 8f))
    }

    private fun assertSpan(
        what: String,
        expected: Span,
        actual: Span,
    ) {
        assertEquals(what, expected.top, actual.top, 0.01f)
        assertEquals(what, expected.bottom, actual.bottom, 0.01f)
    }
}
