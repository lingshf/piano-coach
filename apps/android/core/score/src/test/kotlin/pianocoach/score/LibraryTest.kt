package pianocoach.score

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** The library rules of docs/ux.md "Library" over the real catalog (D12). */
class LibraryTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val catalog = LibraryCatalog.parse(File(fixtures, "library/catalog.json").readText())
    private val pieces = catalog.pieces

    private fun ids(filter: LibraryFilter) = catalog.select(pieces, filter, { it }, { it.title.en }).map { it.id }

    private fun piece(id: String) = pieces.single { it.id == id }

    @Test
    fun parsesLevelsFacetsAndEveryPiece() {
        assertEquals((1..6).toList(), catalog.levels.map { it.level })
        assertEquals("启蒙", catalog.level(1)!!.name.zh)
        assertEquals(listOf("period", "type", "origin", "skill"), catalog.facets.map { it.id })
        assertEquals(43, pieces.size)
        val jasmine = piece("jasmine-flower")
        assertEquals("茉莉花", jasmine.title.zh)
        assertEquals(2, jasmine.level)
        assertEquals("library/scores/jasmine-flower.musicxml", jasmine.file)
        assertTrue(pieces.all { it.level in 1..6 && it.tags.all { t -> catalog.facetOf(t) != null } })
    }

    @Test
    fun searchMatchesBothTitlesComposerAndPinyinIgnoringCaseSpacesAndAccents() {
        for (q in listOf("茉莉花", "jasmine", "JASMINE flower", "mo li hua", "molihua", "mlh")) {
            assertTrue(q, "jasmine-flower" in ids(LibraryFilter(query = q)))
        }
        assertTrue("debussy-clair-de-lune" in ids(LibraryFilter(query = "德彪西")))
        assertTrue("satie-gymnopedie-1" in ids(LibraryFilter(query = "gymnopedie")))
        assertTrue("fur-elise" in ids(LibraryFilter(query = "fur elise")))
        assertEquals(emptyList<String>(), ids(LibraryFilter(query = "zzzz")))
        assertEquals(pieces.size, ids(LibraryFilter(query = "  ")).size)
    }

    @Test
    fun tagsAreOrWithinAFacetAndAndAcrossFacets() {
        val baroqueOrModern = ids(LibraryFilter(tags = setOf("baroque", "modern"))).toSet()
        assertEquals(pieces.filter { "baroque" in it.tags || "modern" in it.tags }.map { it.id }.toSet(), baroqueOrModern)
        val folkInChina = ids(LibraryFilter(tags = setOf("folk", "china"))).toSet()
        assertEquals(pieces.filter { "folk" in it.tags && "china" in it.tags }.map { it.id }.toSet(), folkInChina)
        assertTrue("jasmine-flower" in folkInChina)
        assertFalse("sakura" in folkInChina)
    }

    @Test
    fun levelLengthAndSort() {
        assertEquals(pieces.filter { it.level == 6 }.map { it.id }.toSet(), ids(LibraryFilter(level = 6)).toSet())
        assertEquals(PieceLength.SHORT, PieceLength.of(59))
        assertEquals(PieceLength.MEDIUM, PieceLength.of(60))
        assertEquals(PieceLength.MEDIUM, PieceLength.of(180))
        assertEquals(PieceLength.LONG, PieceLength.of(181))
        val long = ids(LibraryFilter(lengths = setOf(PieceLength.LONG)))
        assertEquals(pieces.filter { it.durationSeconds!! > 180 }.map { it.id }.toSet(), long.toSet())
        val byLevel = catalog.select(pieces, LibraryFilter(), { it }, { it.title.en })
        assertEquals(byLevel.map { it.level }, byLevel.map { it.level }.sortedBy { it })
        val byTitle = ids(LibraryFilter(sort = LibrarySort.TITLE))
        assertEquals(listOf("debussy-arabesque-1", "burgmuller-arabesque", "auld-lang-syne"), byTitle.take(3))
    }

    @Test
    fun anItemWithoutACatalogRecordIsUnratedAndSearchedByTitle() {
        val items = pieces.map { it.id } + "mine"
        val select = { f: LibraryFilter ->
            catalog.select(items, f, { id -> pieces.firstOrNull { it.id == id } }, { id -> pieces.firstOrNull { it.id == id }?.title?.en ?: "My Song" })
        }
        assertEquals(listOf("mine"), select(LibraryFilter(unrated = true)))
        assertEquals(listOf("mine"), select(LibraryFilter(query = "my song")))
        assertFalse("mine" in select(LibraryFilter(level = 1)))
        assertFalse("mine" in select(LibraryFilter(tags = setOf("folk"))))
        assertEquals("mine", select(LibraryFilter()).last())
        val recent = catalog.select(items, LibraryFilter(sort = LibrarySort.RECENT), { null }, { it }, { if (it == "sakura") 5L else null })
        assertEquals("sakura", recent.first())
    }
}
