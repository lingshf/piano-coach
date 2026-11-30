package io.github.lingshf.pianocoach

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.score.LibraryAssets
import io.github.lingshf.pianocoach.score.PrivateFolderState
import io.github.lingshf.pianocoach.score.ScoreEngine
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.ui.LibraryScreen
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.annotation.Config
import pianocoach.score.LibraryCatalog
import pianocoach.score.LibraryFilter

/** The library (docs/ux.md "Library", D12) over the real bundled catalog and scores. */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34], qualifiers = "w1280dp-h800dp-land-mdpi")
class LibraryUiTest {
    @get:Rule val compose = createComposeRule()

    private val app = ApplicationProvider.getApplicationContext<android.app.Application>()
    private val engine = ScoreEngine(app)
    private val catalog: LibraryCatalog = runBlocking { checkNotNull(engine.catalog()) }
    private val bundled = runBlocking { engine.listScores() }
    private val imported = ScoreInfo("mine.musicxml", "My Song", imported = true)

    @Test
    fun everyCatalogPieceIsBundledUnderItsHistoryNameAndInLibraryOrder() {
        val byId = bundled.mapNotNull { s -> s.piece?.let { it.id to s } }.toMap()
        assertEquals(catalog.pieces.map { it.id }.toSet(), byId.keys)
        // Existing asset names are history ids and stay (AN17 renamed the PDMX Für Elise).
        assertEquals("fur-elise-woo59.musicxml", byId.getValue("fur-elise").asset)
        assertEquals("fur-elise.musicxml", byId.getValue("fur-elise-easy").asset)
        assertEquals("twinkle.musicxml", bundled.first().asset)
        val levels = bundled.map { it.piece?.level ?: Int.MAX_VALUE }
        assertEquals(levels.sorted(), levels)
        // Third-party pieces are credited under the score; the project's own arrangements are not.
        assertTrue(byId.getValue("jasmine-flower").attribution!!.contains("CC0"))
        assertNull(byId.getValue("twinkle").attribution)
        assertNotNull(bundled.firstOrNull { it.asset == "prelude-in-c.musicxml" && it.piece == null })
        assertEquals("Twinkle, Twinkle, Little Star", byId.getValue("twinkle").title)
        assertEquals("twinkle.musicxml", LibraryAssets.assetName("scores/twinkle.musicxml"))
    }

    @Test
    fun searchAndFiltersNarrowTheAdultList() {
        var filter by mutableStateOf(LibraryFilter())
        var opened: ScoreInfo? = null
        compose.setContent {
            LibraryScreen(bundled + imported, catalog, filter, emptyList(), null, onFilter = { filter = it }, onOpen = { opened = it }, onClose = {})
        }
        compose.onNodeWithTag("librarySearch").performTextInput("mlh")
        compose.waitForIdle()
        compose.onAllNodesWithTag("library-jasmine-flower.musicxml").assertCountEquals(1)
        compose.onAllNodesWithTag("library-twinkle.musicxml").assertCountEquals(0)
        compose.onNodeWithTag("library-jasmine-flower.musicxml").performClick()
        assertEquals("jasmine-flower", opened?.piece?.id)

        filter = LibraryFilter()
        compose.onNodeWithTag("level-unrated").performScrollTo().performClick()
        compose.waitForIdle()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("library-mine.musicxml"))
        compose.onNodeWithTag("library-mine.musicxml").assertIsDisplayed()
        compose.onAllNodesWithTag("library-twinkle.musicxml").assertCountEquals(0)

        filter = LibraryFilter()
        compose.onNodeWithTag("tag-china").performScrollTo().performClick()
        compose.onNodeWithTag("tag-japan").performScrollTo().performClick()
        compose.waitForIdle()
        val expected = catalog.pieces.count { "china" in it.tags || "japan" in it.tags }
        compose.onNodeWithText("$expected of ${bundled.size + 1} pieces").assertIsDisplayed()

        val info = "libraryInfo-${bundled.first { it.piece?.id == "sakura" }.asset}"
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag(info))
        compose.onNodeWithTag(info).performClick()
        compose.onNodeWithTag("pieceAttribution").assertIsDisplayed()
    }

    @Test
    fun privatePiecesAreMarkedAndTheFolderSaysWhatItAdded() {
        val base = bundled.first { it.piece != null }
        val mine = ScoreInfo("private:p-mine", "Private Song", piece = base.piece!!.copy(id = "p-mine", source = "private"))
        var folder by mutableStateOf<PrivateFolderState?>(null)
        var picks = 0
        var removed = 0
        compose.setContent {
            LibraryScreen(
                bundled + mine,
                catalog,
                LibraryFilter(),
                emptyList(),
                null,
                onFilter = {},
                onOpen = {},
                onClose = {},
                privateFolder = folder,
                onPickPrivateFolder = { picks++ },
                onRemovePrivateFolder = { removed++ },
            )
        }
        compose.onNodeWithTag("addPrivateFolder").performClick()
        assertEquals(1, picks)

        folder = PrivateFolderState("scores", 1)
        compose.waitForIdle()
        compose.onNodeWithTag("privateFolderSummary").assertIsDisplayed()
        compose.onNodeWithText("Private scores: scores · 1 piece").assertIsDisplayed()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("library-private:p-mine"))
        compose.onNodeWithText("private", substring = true).assertIsDisplayed()
        compose.onNodeWithTag("libraryList").performScrollToNode(hasTestTag("privateFolder"))
        compose.onNodeWithTag("removePrivateFolder").performClick()
        assertEquals(1, removed)

        folder = PrivateFolderState("scores", 0, "it has no catalog.json")
        compose.waitForIdle()
        compose.onNodeWithTag("privateFolderError").assertIsDisplayed()
    }
}
