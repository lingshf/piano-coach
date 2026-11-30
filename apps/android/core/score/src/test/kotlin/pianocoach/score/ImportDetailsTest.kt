package pianocoach.score

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ImportDetailsTest {
    @Test
    fun titleAndComposerArePrefilledFromTheFileIntoTheirLanguage() {
        val xml =
            """<score-partwise><work><work-title>小星星 / Twinkle</work-title></work>
              <identification><creator type="lyricist">X</creator><creator id="c" type='composer'> 莫扎特 </creator></identification>
            </score-partwise>"""
        assertEquals(ImportDetails(Bilingual("小星星", "Twinkle"), Bilingual("莫扎特", "")), ImportDetails.prefill(xml, "file"))
        assertEquals(
            "a file with no title or composer gets its file name",
            ImportDetails(Bilingual("", "my song"), Bilingual("", "")),
            ImportDetails.prefill("<score-partwise/>", "my song"),
        )
        assertEquals(Bilingual("", "AC/DC"), ImportDetails.split("AC/DC"))
    }

    @Test
    fun onlyTagsFromTheCatalogVocabularyAreKnown() {
        val catalog = LibraryCatalog(emptyList(), listOf(TagFacet("style", Bilingual("风格", "Style"), mapOf("folk" to Bilingual("民谣", "Folk")))), emptyList())
        val d = ImportDetails(Bilingual("", "T"), tags = setOf("folk", "my-own"))
        assertEquals(setOf("my-own"), d.unknownTags(catalog))
        assertEquals("without a catalog no tag is known", setOf("folk", "my-own"), d.unknownTags(null))
    }

    @Test
    fun detailsRoundTripAndBadFilesAreIgnored() {
        val d = ImportDetails(Bilingual("小星星", "Twinkle"), Bilingual("", "Mozart"), 2, setOf("folk"))
        assertEquals(d, ImportDetails.decode(d.encode()))
        assertEquals(ImportDetails(Bilingual("", "T")), ImportDetails.decode("""{"title":{"en":"T"},"level":9}"""))
        assertNull(ImportDetails.decode("not json"))
        assertNull("a piece needs a title", ImportDetails.decode("""{"title":{"zh":" ","en":""}}"""))
    }
}
