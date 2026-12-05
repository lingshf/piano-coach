package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.score.FileFingeringStore
import io.github.lingshf.pianocoach.score.UnreadableFingeringException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import pianocoach.score.FingerMark
import pianocoach.score.FingerMarks
import pianocoach.score.FingeringDisplay
import java.io.File

class FingeringStoreTest {
    @get:Rule
    val dir = TemporaryFolder()

    @Test
    fun marksAndTheDisplaySurviveARestart() =
        runTest {
            val store = FileFingeringStore(dir.root, Dispatchers.Unconfined)
            assertEquals("key notes until changed", FingeringDisplay.KEY_NOTES, store.readDisplay())
            assertTrue(store.readMarks().of("bundled:a").isEmpty())
            store.writeMarks(FingerMarks.empty().apply { set("bundled:a", 3, "E4", 2) })
            store.writeDisplay(FingeringDisplay.ALL)

            val again = FileFingeringStore(dir.root, Dispatchers.Unconfined)
            assertEquals(mapOf(3 to FingerMark("E4", 2)), again.readMarks().of("bundled:a"))
            assertEquals(FingeringDisplay.ALL, again.readDisplay())
            assertEquals("""{"fingering":"all"}""", File(dir.root, "display.json").readText())

            // The earlier on/off switch: off stays off, on becomes the new default.
            File(dir.root, "display.json").writeText("""{"fingering":false}""")
            assertEquals(FingeringDisplay.OFF, again.readDisplay())
            File(dir.root, "display.json").writeText("""{"fingering":true}""")
            assertEquals(FingeringDisplay.KEY_NOTES, again.readDisplay())
        }

    @Test
    fun unreadableMarksAreSetAsideNotLost() =
        runTest {
            File(dir.root, "fingering.json").writeText("not json")
            val store = FileFingeringStore(dir.root, Dispatchers.Unconfined)
            val e = assertThrows(UnreadableFingeringException::class.java) { kotlinx.coroutines.runBlocking { store.readMarks() } }
            assertTrue(e.setAside)
            assertEquals("not json", File(dir.root, "fingering.json.unreadable").readText())
            assertTrue("a new file may start", store.readMarks().of("x").isEmpty())

            File(dir.root, "fingering.json").writeText("[]")
            assertThrows(UnreadableFingeringException::class.java) { kotlinx.coroutines.runBlocking { store.readMarks() } }
            assertEquals("an earlier copy is kept", "not json", File(dir.root, "fingering.json.unreadable").readText())
            assertEquals("[]", File(dir.root, "fingering.json.unreadable-1").readText())
        }
}
