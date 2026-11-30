package io.github.lingshf.pianocoach

import androidx.test.core.app.ApplicationProvider
import io.github.lingshf.pianocoach.score.DirFolder
import io.github.lingshf.pianocoach.score.ScoreEngine
import io.github.lingshf.pianocoach.score.ScoreFolder
import io.github.lingshf.pianocoach.ui.AppCore
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import pianocoach.score.PrivateLibrary

/** AN24: private pieces from a lingshf/scores checkout are read in place by the real ScoreEngine. */
@RunWith(RobolectricTestRunner::class)
class ScoreEnginePrivateTest {
    @get:Rule val tmp = TemporaryFolder()

    private val app = ApplicationProvider.getApplicationContext<android.app.Application>()
    private val shared = app.assets.open("library/catalog.json").use { JSONObject(it.readBytes().decodeToString()) }
    private val xml = "<score-partwise version=\"4.0\"><work><work-title>Mine</work-title></work><part-list/></score-partwise>"

    private fun piece(
        id: String,
        file: String,
    ) = JSONObject(shared.getJSONArray("pieces").getJSONObject(0).toString()).put("id", id).put("file", file).put("source", PrivateLibrary.SOURCE)

    private fun writeCatalog(vararg pieces: JSONObject) {
        val catalog = JSONObject(shared.toString()).put("pieces", JSONArray(pieces.toList()))
        tmp.root.resolve(PrivateLibrary.CATALOG_FILE).writeText(catalog.toString())
    }

    @Test
    fun privatePiecesAreListedReadInPlaceAndForgotten() =
        runBlocking {
            val checkout = tmp.root
            checkout.resolve("pieces").mkdirs()
            checkout.resolve("pieces/mine.musicxml").writeText(xml)
            writeCatalog(piece("p-mine", "pieces/mine.musicxml"), piece("p-gone", "pieces/gone.musicxml"))
            val opened = mutableListOf<String>()
            val engine =
                ScoreEngine(app) { uri: String ->
                    opened += uri
                    DirFolder(checkout) as ScoreFolder
                }
            val bundled = engine.listScores()
            assertNull(engine.privateFolder())

            engine.setPrivateFolder("content://tree/scores")
            val list = engine.listScores()
            val mine = list.single { it.isPrivate }
            assertEquals("bundled first, then the private pieces whose file exists", bundled + mine, list)
            assertEquals("private:p-mine", mine.asset)
            assertEquals("private:p-mine", AppCore.historyId(mine))
            assertEquals(1, engine.privateFolder()?.pieces)
            assertEquals(checkout.name, engine.privateFolder()?.name)
            assertEquals("read in place", xml, engine.read(mine))
            assertTrue(opened.all { it == "content://tree/scores" })
            assertEquals(
                "nothing is copied into the app",
                null,
                app.filesDir
                    .resolve("imported")
                    .list()
                    ?.firstOrNull { "mine" in it },
            )

            // A piece that breaks the rules rejects the whole private catalog, with the reason.
            writeCatalog(piece("p-mine", "../mine.musicxml"))
            assertEquals(bundled, engine.listScores())
            assertEquals(0, engine.privateFolder()?.pieces)
            assertTrue(
                engine
                    .privateFolder()
                    ?.error
                    .orEmpty()
                    .contains("p-mine"),
            )

            engine.setPrivateFolder(null)
            assertEquals(bundled, engine.listScores())
            assertNull(engine.privateFolder())
        }

    @Test
    fun aMissingCatalogIsReportedNotThrown() =
        runBlocking {
            val engine = ScoreEngine(app) { DirFolder(tmp.root) }
            val bundled = engine.listScores()
            engine.setPrivateFolder("content://tree/empty")
            assertEquals(bundled, engine.listScores())
            assertTrue(
                engine
                    .privateFolder()
                    ?.error
                    .orEmpty()
                    .contains(PrivateLibrary.CATALOG_FILE),
            )
        }
}
