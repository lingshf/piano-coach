package pianocoach.score

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** AN15: measure and system boxes from the shared Verovio page of twinkle. */
class PageLayoutTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    @Test
    fun findsEverySystemAndMeasureInReadingOrder() {
        val layout = PageLayout.parse(File(fixtures, "verovio/twinkle.page1.svg").readText())
        val mei = ExpectedEventBuilder.parseMei(File(fixtures, "verovio/twinkle.mei").readText())
        val measures =
            mei.notes.values
                .sortedBy { it.measureNumber }
                .map { it.measureId }
                .distinct()

        assertEquals(3, layout.systems.size)
        assertEquals(1600f / 1252f, layout.aspect, 1e-4f)
        assertEquals(measures, layout.systems.flatMap { it.measures.keys })
        layout.systems.zipWithNext { a, b -> assertTrue("systems top to bottom", a.box.bottom < b.box.top) }
        for (s in layout.systems) {
            s.measures.values.zipWithNext { a, b -> assertTrue("measures left to right", a.right <= b.left + 1e-3f) }
            for (b in s.measures.values) {
                assertTrue("inside the page: $b", b.left >= 0f && b.right <= 1f && b.top >= 0f && b.bottom <= 1f)
                // Both staves: the box spans the treble's top line to the bass's bottom line.
                assertEquals(s.box.top, b.top, 1e-4f)
                assertEquals(s.box.bottom, b.bottom, 1e-4f)
            }
        }
        assertEquals("every note is on the one page", mei.notes.keys, layout.noteIds)
        assertEquals(2, layout.systemOf(measures.last()))
        assertEquals(-1, layout.systemOf("nope"))
    }

    /** AN18 (R8.11): a system's extent is everything it draws, up to the neighbours' staves. */
    @Test
    fun aSystemSpansWhatItDrawsButNotItsNeighboursStaves() {
        val svg =
            """
            <svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" viewBox="0 0 100 100">
              <svg class="definition-scale" viewBox="0 0 1000 1000">
                <g class="page-margin" transform="translate(0, 0)">
                  <g class="system">
                    <g id="m1" class="measure">
                      <g class="staff"><path d="M0 200 L1000 200"/><path d="M0 300 L1000 300"/></g>
                      <g class="slur"><path d="M100,150 C200,40 300,40 400,150"/></g>
                      <g class="pedal"><polyline points="100,420 200,450"/></g>
                      <g class="trill"><path d="m10 10 l5 900"/></g>
                    </g>
                    <g class="section placeholder systemMilestone"><ellipse cx="0" cy="550" rx="10" ry="10"/></g>
                  </g>
                  <g class="system">
                    <g id="m2" class="measure">
                      <g class="staff"><path d="M0 600 L1000 600"/><path d="M0 700 L1000 700"/></g>
                      <g class="clef"><use xlink:href="#E050" transform="translate(100, 800) scale(0.72, 0.72)"/></g>
                    </g>
                  </g>
                </g>
              </svg>
            </svg>
            """.trimIndent()
        val (first, second) = PageLayout.parse(svg).systems
        assertEquals("a slur's curve above the staves", 0.04f, first.drawnTop, 1e-4f)
        assertEquals("a pedal mark below; relative paths and placeholders are not measured", 0.45f, first.drawnBottom, 1e-4f)
        assertEquals(0.2f, first.box.top, 1e-4f)
        assertEquals("a glyph reaching up stops at the previous system's staves", 0.3f, second.drawnTop, 1e-4f)
        assertEquals("and down at the page's end", 1f, second.drawnBottom, 1e-4f)
    }

    @Test
    fun theSharedPageSystemsReachBeyondTheirStavesWithoutOverlapping() {
        val layout = PageLayout.parse(File(fixtures, "verovio/twinkle.page1.svg").readText())
        for (s in layout.systems) assertTrue("$s draws more than its staves", s.drawnTop < s.box.top && s.drawnBottom >= s.box.bottom)
        layout.systems.zipWithNext { a, b -> assertTrue("$a then $b", a.drawnBottom <= b.box.top && b.drawnTop >= a.box.bottom) }
    }

    @Test
    fun aTapPicksTheNearestNoteheadWithinAStaffSpace() {
        val layout = PageLayout.parse(File(fixtures, "verovio/twinkle.page1.svg").readText())
        val pitched = layout.noteIds.filter { it in layout.noteHeads }
        assertTrue(pitched.size >= 20)
        for (id in pitched) {
            val b = layout.noteHeads.getValue(id)
            assertTrue("$id head is not on its staves", layout.systems.any { s -> b.top >= s.box.top - 0.05f && b.bottom <= s.box.bottom + 0.05f })
            assertEquals(id, layout.noteAt((b.left + b.right) / 2, (b.top + b.bottom) / 2))
            assertEquals(id, layout.noteAt(b.right + (b.right - b.left) / 4, (b.top + b.bottom) / 2))
        }
        assertEquals(null, layout.noteAt(0.001f, 0.999f))
    }

    @Test
    fun anythingButAVerovioPageSaysWhyItCannotBeFollowed() {
        fun reason(svg: String) = assertThrows(IllegalArgumentException::class.java) { PageLayout.parse(svg) }.message!!
        assertTrue(reason("not svg").startsWith("the page is not readable SVG"))
        assertEquals("the page has no size (viewBox)", reason("<svg/>"))
        assertEquals(
            "no measures were found on the page",
            reason(
                """<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 50"><svg class="definition-scale" viewBox="0 0 1000 500"/></svg>""",
            ),
        )
    }
}
