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
        SystemLayout(Box(0f, top, 1f, top + 0.2f), measures.associateWith { Box(0f, top, 1f, top + 0.2f) })

    // Two pages, each 1000 px high at 500 px wide, with systems at 10 % and 60 % of the page.
    private val pages =
        listOf(
            PageLayout(0.5f, listOf(system(0.1f, "a", "b"), system(0.6f, "c"))),
            PageLayout(0.5f, listOf(system(0.1f, "d"), system(0.6f, "e"))),
        )
    private val pad = 0.2f * 1000 * ScoreFollow.SYSTEM_PAD

    @Test
    fun spansAreTheMeasuresSystemAndTheNextAcrossPages() {
        val (current, next) = ScoreFollow.spans(pages, "c", 500f)!!
        assertEquals(Span(600 - pad, 800 + pad), current)
        assertEquals("the next system is on the next page", Span(1100 - pad, 1300 + pad), next)
        val (last, afterLast) = ScoreFollow.spans(pages, "e", 500f)!!
        assertEquals("the last system has no next one", last, afterLast)
        assertNull(ScoreFollow.spans(pages, "missing", 500f))
    }

    @Test
    fun scrollsOnlyWhenTheCurrentOrNextSystemIsOutOfView() {
        val (a, b) = ScoreFollow.spans(pages, "a", 500f)!!
        assertNull("both in view", ScoreFollow.target(0, 900, a, b))

        val (c, d) = ScoreFollow.spans(pages, "c", 500f)!!
        assertEquals("the next system is cut off: turn to the current one", c.top.toInt(), ScoreFollow.target(0, 900, c, d))
        assertNull("after the turn both are in view", ScoreFollow.target(c.top.toInt(), 900, c, d))

        // Back to a section start above the view.
        assertEquals(a.top.toInt(), ScoreFollow.target(c.top.toInt(), 900, a, b))
        // A view too small for two systems still shows the current one from its top.
        assertEquals(c.top.toInt(), ScoreFollow.target(0, 300, c, d))
        assertTrue(ScoreFollow.target(2000, 300, a, b)!! >= 0)
    }
}
