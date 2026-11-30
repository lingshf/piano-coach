package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

/** Private pieces from a lingshf/scores checkout (docs/ux.md), as Windows #87 reads them. */
class PrivateLibraryTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val sharedText = File(fixtures, "library/catalog.json").readText()
    private val shared = LibraryCatalog.parse(sharedText)
    private val sharedJson = Json.parseToJsonElement(sharedText).jsonObject
    private val template =
        sharedJson
            .getValue("pieces")
            .jsonArray
            .first()
            .jsonObject

    private fun piece(
        id: String,
        file: String,
        source: String = "private",
    ) = JsonObject(template + mapOf("id" to JsonPrimitive(id), "file" to JsonPrimitive(file), "source" to JsonPrimitive(source)))

    private fun catalog(
        vararg pieces: JsonObject,
        base: JsonObject = sharedJson,
    ) = JsonObject(base + ("pieces" to JsonArray(pieces.toList()))).toString()

    @Test
    fun privatePiecesWhoseFilesExistJoinTheLibrary() {
        val text = catalog(piece("p-one", "pieces/one.musicxml"), piece("p-gone", "pieces/gone.musicxml"))
        val pieces = PrivateLibrary.load(text, shared) { it == listOf("pieces", "one.musicxml") }
        assertEquals("a piece whose file is missing is skipped", listOf("p-one"), pieces.map { it.id })
        assertEquals(PrivateLibrary.SOURCE, pieces.single().source)
    }

    @Test
    fun anyInvalidPieceOrADifferentVocabularyRejectsTheCatalog() {
        val bad =
            mapOf(
                "not private" to catalog(piece("p-a", "a.musicxml", source = "bundled")),
                "a built-in id" to catalog(piece(shared.pieces.first().id, "a.musicxml")),
                "a duplicate id" to catalog(piece("p-a", "a.musicxml"), piece("p-a", "b.musicxml")),
                "a file outside the checkout" to catalog(piece("p-a", "../a.musicxml")),
                "an absolute file" to catalog(piece("p-a", "/etc/a.musicxml")),
                "other levels" to
                    catalog(
                        piece("p-a", "a.musicxml"),
                        base = JsonObject(sharedJson + ("levels" to JsonArray(sharedJson.getValue("levels").jsonArray.drop(1)))),
                    ),
            )
        for ((why, text) in bad) {
            val result = runCatching { PrivateLibrary.load(text, shared) { true } }
            assertTrue("$why is rejected: $result", result.exceptionOrNull() is IllegalArgumentException)
        }
    }

    @Test
    fun pathsStayInsideTheCheckout() {
        assertEquals(listOf("a", "b.musicxml"), PrivateLibrary.segments("a/./b.musicxml"))
        for (p in listOf("", "/a", "a\\b", "C:a", "a/../b", "..")) assertNull(p, PrivateLibrary.segments(p))
    }
}
