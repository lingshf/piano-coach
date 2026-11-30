package io.github.lingshf.pianocoach

import androidx.test.core.app.ApplicationProvider
import io.github.lingshf.pianocoach.score.ScoreEngine
import io.github.lingshf.pianocoach.score.ScoreInfo
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import pianocoach.score.Bilingual
import pianocoach.score.ImportDetails
import pianocoach.score.ScoreImportException
import java.io.File

/** AN9 storage in the real ScoreEngine: app-private copies only; no Verovio call is made. */
@RunWith(RobolectricTestRunner::class)
class ScoreEngineImportTest {
    private val app = ApplicationProvider.getApplicationContext<android.app.Application>()
    private val dir = File(app.filesDir, "imported")

    @Test
    fun importsAreStoredPrivatelyListedAndRemoved() =
        runBlocking {
            val engine = ScoreEngine(app)
            val bundled = engine.listScores()
            val xml = "<score-partwise><work><work-title>Mine</work-title></work></score-partwise>"
            val a = engine.importScore({ "../x/Mine.xml" }) { xml.byteInputStream() }
            val b = engine.importScore({ "Mine.mxl" }) { xml.byteInputStream() }
            assertEquals(ScoreInfo("Mine.musicxml", "Mine", imported = true).withDetails(ImportDetails(Bilingual("", "Mine"))), a)
            assertEquals("Mine 2.musicxml", b.asset)
            assertEquals(setOf("Mine.musicxml", "Mine 2.musicxml"), dir.list()!!.toSet())
            assertEquals(bundled + listOf(a, b), engine.listScores())

            try {
                engine.importScore({ "bad.xml" }) { "<html/>".byteInputStream() }
                throw AssertionError("accepted a non-score")
            } catch (e: ScoreImportException) {
                assertEquals(ScoreImportException.Reason.NOT_MUSICXML, e.reason)
            }
            assertEquals("nothing stored for a rejected file", 2, dir.list()!!.size)

            // Saved details (docs/ux.md) sit beside the copy, list with it and go with it.
            val details = ImportDetails(Bilingual("我的", "Mine"), Bilingual("", "Me"), 3, setOf("dance"))
            val saved = engine.saveDetails(a, details)
            assertEquals(details, saved.details)
            assertEquals(bundled + listOf(saved, b), engine.listScores())

            engine.deleteScore(saved)
            engine.deleteScore(saved)
            engine.deleteScore(bundled.first())
            assertEquals(bundled + listOf(b), engine.listScores())
            assertFalse(File(dir, "Mine.musicxml").exists())
            assertFalse(File(dir, "Mine.musicxml.details.json").exists())

            // A directory with content cannot be deleted, so removal fails and says so.
            val stuck = File(dir, "Stuck.musicxml").apply { mkdirs() }
            File(stuck, "x").writeText("x")
            val failure = runCatching { engine.deleteScore(ScoreInfo("Stuck.musicxml", "Stuck", imported = true)) }.exceptionOrNull()
            assertTrue("a failed removal is reported: $failure", failure is java.io.IOException)
            assertTrue(stuck.exists())

            val outside = File(app.filesDir, "keep.musicxml").apply { writeText("x") }
            runCatching { engine.deleteScore(ScoreInfo("../keep.musicxml", "x", imported = true)) }
            assertTrue("a path outside the import folder is never touched", outside.exists())
        }

    @Test
    fun existingDetailsThatCannotBeReadAreKeptAndMarkedNotSilentlyReplaced() =
        runBlocking {
            dir.deleteRecursively()
            val engine = ScoreEngine(app)
            val xml = "<score-partwise><work><work-title>Original</work-title></work></score-partwise>"
            val a = engine.importScore({ "A.xml" }) { xml.byteInputStream() }
            val b = engine.importScore({ "B.xml" }) { xml.byteInputStream() }
            assertFalse("a score without saved details is prefilled silently", engine.listScores().last().detailsUnreadable)
            engine.saveDetails(a, ImportDetails(Bilingual("", "Edited"), level = 3))
            File(dir, "A.musicxml.details.json").writeText("{not json")
            // A read failure (here: a folder where the file should be) is the other way details go unreadable.
            File(dir, "B.musicxml.details.json").mkdirs()

            val listed = engine.listScores().filter { it.imported }
            assertEquals(listOf(true, true), listed.map { it.detailsUnreadable })
            assertEquals("{not json", File(dir, "A.musicxml.details.json").readText())

            val fixed = engine.saveDetails(listed.first { it.asset == a.asset }, ImportDetails(Bilingual("", "Again")))
            assertFalse(fixed.detailsUnreadable)
            assertEquals("the unreadable copy is set aside, not overwritten", "{not json", File(dir, "A.musicxml.details.json.unreadable").readText())
            assertEquals("Again", engine.listScores().first { it.asset == a.asset }.title)
            assertTrue(File(dir, "B.musicxml.details.json").isDirectory)

            val unknown = runCatching { engine.saveDetails(fixed, ImportDetails(Bilingual("", "Again"), tags = setOf("my-own"))) }.exceptionOrNull()
            assertTrue("a tag outside the catalog is refused: $unknown", unknown is IllegalArgumentException)
            assertEquals(ImportDetails(Bilingual("", "Again")), engine.listScores().first { it.asset == a.asset }.details)
            assertEquals(b.asset, listed.last().asset)
        }
}
