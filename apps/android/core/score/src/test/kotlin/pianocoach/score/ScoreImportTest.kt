package pianocoach.score

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

/** AN9: which imported files are accepted and how they are stored. */
class ScoreImportTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    private fun reason(block: () -> Unit): ScoreImportException.Reason {
        try {
            block()
        } catch (e: ScoreImportException) {
            return e.reason
        }
        fail("expected ScoreImportException")
        throw AssertionError()
    }

    private fun zip(vararg entries: Pair<String, ByteArray>): ByteArray {
        val out = ByteArrayOutputStream()
        ZipOutputStream(out).use { z ->
            for ((name, bytes) in entries) {
                z.putNextEntry(ZipEntry(name))
                z.write(bytes)
                z.closeEntry()
            }
        }
        return out.toByteArray()
    }

    @Test
    fun bundledScoresAreAcceptedWithATitle() {
        val scores = File(fixtures, "scores").listFiles()!!.filter { it.name.endsWith(".musicxml") }
        assertTrue(scores.isNotEmpty())
        for (score in scores) {
            val text = ScoreImport.musicXml(score.readBytes())
            assertNotNull(score.name, ScoreImport.title(text))
        }
    }

    @Test
    fun contentDecidesNotTheName() {
        assertTrue(ScoreImport.musicXml("""<?xml version="1.0"?><score-timewise version="4.0"/>""".toByteArray()).contains("score-timewise"))
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml("<html></html>".toByteArray()) })
        assertEquals(ScoreImportException.Reason.EMPTY, reason { ScoreImport.musicXml(ByteArray(0)) })
        assertEquals(ScoreImportException.Reason.TOO_LARGE, reason { ScoreImport.musicXml(ByteArray(ScoreImport.MAX_BYTES + 1)) })
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml(byteArrayOf(0x50, 0x4B, 0x03, 0x04, 0, 0)) })
    }

    @Test
    fun utf16AndBomDecodeToTheSameUtf8Text() {
        val score = File(fixtures, "scores").listFiles()!!.first { it.name.endsWith(".musicxml") }
        val data = score.readBytes()
        val utf8 = ScoreImport.decode(data)
        val body = String(data, Charsets.UTF_8)
        val variants =
            listOf(
                byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + body.toByteArray(Charsets.UTF_16LE),
                byteArrayOf(0xFE.toByte(), 0xFF.toByte()) + body.toByteArray(Charsets.UTF_16BE),
                byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte()) + data,
            )
        for (v in variants) assertEquals(utf8, ScoreImport.musicXml(v))
        val declared = byteArrayOf(0xFF.toByte(), 0xFE.toByte()) + """<?xml version="1.0" encoding="UTF-16"?><score-partwise/>""".toByteArray(Charsets.UTF_16LE)
        assertEquals("""<?xml version="1.0" encoding="UTF-8"?><score-partwise/>""", ScoreImport.decode(declared))
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.decode(byteArrayOf(0x3C, 0x73, 0xFF.toByte(), 0xFE.toByte(), 0x3E)) })
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml("<score-partwise/>".toByteArray(Charsets.UTF_16LE)) })
    }

    @Test
    fun mxlUsesTheContainerRootfile() {
        val container =
            """<container><rootfiles><rootfile full-path="music/score.xml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>"""
        val mxl =
            zip(
                "mimetype" to "application/vnd.recordare.musicxml".toByteArray(),
                "decoy.xml" to "<score-partwise><work><work-title>Decoy</work-title></work></score-partwise>".toByteArray(),
                "META-INF/container.xml" to container.toByteArray(),
                "music/score.xml" to "<score-partwise><work><work-title>Real</work-title></work></score-partwise>".toByteArray(),
            )
        assertEquals("Real", ScoreImport.title(ScoreImport.musicXml(mxl)))
        val noContainer = zip("a.musicxml" to "<score-partwise/>".toByteArray())
        assertEquals("<score-partwise/>", ScoreImport.musicXml(noContainer))
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml(zip("readme.txt" to "hi".toByteArray())) })
    }

    @Test
    fun mxlZipBombIsRefused() {
        // ~21 MB of zeros compresses to a few KB; unpacking must stop at the cap.
        val bomb = zip("score.xml" to ByteArray(ScoreImport.MAX_BYTES + 1024))
        assertTrue(bomb.size < 1024 * 1024)
        assertEquals(ScoreImportException.Reason.TOO_LARGE, reason { ScoreImport.musicXml(bomb) })
    }

    @Test
    fun boundedReadStopsAtTheLimit() {
        assertEquals(ScoreImportException.Reason.TOO_LARGE, reason { ScoreImport.readBounded(ByteArrayInputStream(ByteArray(1025)), 1024) })
        assertEquals(1025, ScoreImport.readBounded(ByteArrayInputStream(ByteArray(1025)), 1025).size)
    }

    @Test
    fun storedNamesAreSafeAndUnique() {
        assertEquals("Bach.musicxml", ScoreImport.storedName("Bach.xml", emptySet()))
        assertEquals("Bach 2.musicxml", ScoreImport.storedName("Bach.mxl", setOf("bach.musicxml")))
        assertEquals("Bach 3.musicxml", ScoreImport.storedName("Bach", setOf("Bach.musicxml", "Bach 2.musicxml")))
        assertEquals("x.musicxml", ScoreImport.storedName("../../etc/x.xml", emptySet()))
        assertEquals("hidden.musicxml", ScoreImport.storedName(".hidden", emptySet()))
        assertEquals("Score.musicxml", ScoreImport.storedName("...", emptySet()))
        assertEquals("ab.musicxml", ScoreImport.storedName("a:\u0000b.xml", emptySet()))
        assertFalse(ScoreImport.storedName("a".repeat(300), emptySet()).length > 110)
    }

    @Test
    fun onlyTheDocumentRootDecides() {
        val notScores =
            listOf(
                "<html><!-- <score-partwise/> --></html>",
                "<html><![CDATA[<score-partwise/>]]></html>",
                "<score-partwise-fake/>",
                "<x:score-partwise/>",
                "<!-- open comment <score-partwise/>",
                "text <score-partwise/>",
            )
        for (text in notScores) {
            assertEquals(text, ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml(text.toByteArray()) })
        }
        val prolog =
            "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!-- <html> -->\n" +
                "<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" " +
                "\"http://www.musicxml.org/dtds/partwise.dtd\" [ <!ENTITY a \">\"> ]>\n" +
                "<?pi x?><score-partwise version=\"4.0\"></score-partwise>"
        assertEquals("score-partwise", ScoreImport.rootElement(prolog))
        ScoreImport.musicXml(prolog.toByteArray())
    }

    @Test
    fun everyArchiveEntryCountsTowardTheLimits() {
        val score = "score.musicxml" to "<score-partwise/>".toByteArray()
        val many = Array(ScoreImport.MAX_ENTRIES) { "unused/$it.txt" to ByteArray(0) }
        assertEquals(ScoreImportException.Reason.TOO_LARGE, reason { ScoreImport.musicXml(zip(*many, score)) })
        assertEquals("<score-partwise/>", ScoreImport.musicXml(zip(*many.copyOf(ScoreImport.MAX_ENTRIES - 1).requireNoNulls(), score)))
        val bomb = "padding.bin" to ByteArray(ScoreImport.MAX_BYTES)
        assertEquals(ScoreImportException.Reason.TOO_LARGE, reason { ScoreImport.musicXml(zip(bomb, score)) })
        // ZipOutputStream refuses duplicate names, so rename the second entry in the bytes.
        val duplicate =
            String(zip("a.musicxml" to "<score-partwise/>".toByteArray(), "b.musicxml" to "<score-partwise/>".toByteArray()), Charsets.ISO_8859_1)
                .replace("b.musicxml", "a.musicxml")
                .toByteArray(Charsets.ISO_8859_1)
        assertEquals(ScoreImportException.Reason.NOT_MUSICXML, reason { ScoreImport.musicXml(duplicate) })
    }
}
