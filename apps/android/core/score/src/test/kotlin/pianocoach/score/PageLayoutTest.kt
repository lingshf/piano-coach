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
