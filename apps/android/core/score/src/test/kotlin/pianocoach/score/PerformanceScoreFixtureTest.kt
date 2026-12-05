package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.io.File
import kotlin.math.roundToLong

/** R8 against `fixtures/complex` and, for scores without repeats or jumps, against the R1 fixtures. */
class PerformanceScoreFixtureTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")
    private val complex = File(fixtures, "complex")

    private fun names(dir: File) =
        dir
            .listFiles()!!
            .filter { it.name.endsWith(".musicxml") }
            .map { it.name.removeSuffix(".musicxml") }
            .sorted()

    @Test
    fun complexScoresGiveTheExpectedEventsMeasuresAndTempoMap() {
        val names = names(File(complex, "scores"))
        assertTrue("no complex scores in $complex", names.size >= 6)
        for (name in names) assertComplex(File(complex, "scores/$name.musicxml"), File(complex, "expected/$name.expected-events.json"))
    }

    @Test
    fun aNoteDrawnOnOrHiddenUnderAnotherVoicesTieEndIsNotStruck() {
        val names = names(File(complex, "ties"))
        assertTrue("no R8.4 tie fixtures", names.isNotEmpty())
        for (name in names) assertComplex(File(complex, "ties/$name.musicxml"), File(complex, "ties/$name.expected-events.json"))
    }

    private fun assertComplex(
        scoreFile: File,
        expectedFile: File,
    ) {
        val name = scoreFile.name
        run {
            val score = PerformanceScore.parse(scoreFile.readText())!!
            val want = Json.parseToJsonElement(expectedFile.readText()).jsonObject
            assertEquals("$name tempo", want.getValue("tempo").jsonPrimitive.double, score.tempo, 1e-6)
            assertEquals(
                "$name tempoMap",
                want.getValue("tempoMap").jsonArray.map { it.jsonObject.let { o -> listOf(o.d("quarter"), o.d("bpm")) } },
                score.tempoMap.map { listOf(r(it.quarter), r(it.bpm)) },
            )
            assertEquals(
                "$name measures",
                want.getValue("measures").jsonArray.map { it.jsonObject.let { o -> listOf(o.i("measure"), o.i("occurrence"), o.d("quarter"), o.d("length")) } },
                score.measures.map { listOf(it.measure, it.occurrence, r(it.quarter), r(it.length)) },
            )
            for (hands in HandSelection.entries) {
                val key = hands.name.lowercase()
                assertEquals("$name/$key", want.getValue(key).jsonArray.map(::wireJson), score.events(hands).map(::wireEvent))
            }
        }
    }

    @Test
    fun scoresWithoutRepeatsGiveExactlyTheR1Events() {
        val names = names(File(fixtures, "scores"))
        assertTrue(names.isNotEmpty())
        for (name in names) {
            val score = PerformanceScore.parse(File(fixtures, "scores/$name.musicxml").readText())!!
            assertTrue(name, score.linear)
            val want = Json.parseToJsonElement(File(fixtures, "expected/$name.expected-events.json").readText()).jsonObject
            for (hands in HandSelection.entries) {
                val key = hands.name.lowercase()
                assertEquals("$name/$key", want.getValue(key).jsonArray.map(::wireJson), score.events(hands).map(::wireEvent))
            }
        }
    }

    @Test
    fun everyRejectedScoreIsRejectedNamingItsMeasure() {
        val reasons = Json.parseToJsonElement(File(complex, "rejected/rejected.json").readText()).jsonObject
        val names = names(File(complex, "rejected"))
        assertEquals(reasons.keys.sorted(), names)
        for (name in names) {
            try {
                PerformanceScore.parse(File(complex, "rejected/$name.musicxml").readText())
                fail("$name was not rejected")
            } catch (e: ScoreRejectedException) {
                val measure =
                    reasons
                        .getValue(name)
                        .jsonPrimitive.content
                        .substringBefore(':')
                assertTrue("$name: ${e.message}", e.message!!.startsWith("$measure:"))
            }
        }
    }

    @Test
    fun aRepeatedPassStartsAgainAndTheTempoMapIsSummedPiecewise() {
        val score = PerformanceScore.parse(File(complex, "scores/synthetic-ds-coda.musicxml").readText())!!
        assertFalse(score.linear)
        val map = score.tempoMap
        val q = map[1].quarter + 1.0
        assertEquals(map[0].quarter.let { (map[1].quarter - it) * 60000 / map[0].bpm } + 60000 / map[1].bpm, score.timeMs(q), 1e-6)
        assertEquals(map[1].bpm, PerformanceScore.bpmAt(map, map[1].quarter), 0.0)
    }

    @Test
    fun timewiseScoresAreLeftToVerovio() {
        val xml = """<?xml version="1.0"?><score-timewise version="4.0"><part-list/></score-timewise>"""
        assertEquals(null, PerformanceScore.parse(xml))
    }

    private fun tempos(
        first: String,
        second: String,
    ) = """
        <score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes>
        <sound tempo="$first"/><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note>
        </measure><measure number="2"><sound tempo="$second"/>
        <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration></note></measure></part></score-partwise>
        """.trimIndent()

    @Test
    fun tempoAndTimingThatCannotBeRepresentedRejectTheScore() {
        for ((first, second) in listOf(
            "9".repeat(400) to "120",
            "120" to "9".repeat(400),
            "1e-320" to "120",
            // Finite, but the Long demo schedule would overflow.
            "0.00000000000000000001" to "120",
            // 2.4e15 ms fits 2^53 at the marked tempo, not at the slowest demo speed.
            "1e-10" to "120",
        )) {
            try {
                PerformanceScore.parse(tempos(first, second))
                fail("${first.take(8)}/${second.take(8)} was accepted")
            } catch (e: ScoreRejectedException) {
                assertTrue(e.message!!, "tempo" in e.message!!)
            }
        }
        assertEquals(listOf(TempoPoint(0.0, 1e300), TempoPoint(4.0, 120.0)), PerformanceScore.parse(tempos("1e300", "120"))!!.tempoMap)
        assertEquals(2.4e14 + 2000, PerformanceScore.parse(tempos("1e-9", "120"))!!.timeMs(8.0), 1.0)
    }

    @Test
    fun theEngraverGetsEveryPartsStavesFromItsFirstMeasure() {
        val nested = File(fixtures, "complex/scores/synthetic-nested-repeats.musicxml").readText()
        val prepared = RendererXml.prepare(nested)
        val doc =
            javax.xml.parsers.DocumentBuilderFactory
                .newInstance()
                .newDocumentBuilder()
                .parse(prepared.byteInputStream())
        val parts = doc.getElementsByTagName("part")
        for (k in 0 until parts.length) {
            val part = parts.item(k) as org.w3c.dom.Element
            val first = part.getElementsByTagName("measure").item(0) as org.w3c.dom.Element
            assertEquals(part.getAttribute("id"), "2", first.getElementsByTagName("staves").item(0)?.textContent)
            val all = part.getElementsByTagName("staves")
            assertTrue((0 until all.length).all { all.item(it).textContent == "2" })
            // Schema order: divisions, key, time, staves, clef.
            val attrs = first.getElementsByTagName("attributes").item(0).childNodes
            val names = (0 until attrs.length).map { attrs.item(it).nodeName }
            assertTrue(names.toString(), names.indexOf("staves") > names.indexOf("time") && names.indexOf("staves") < names.indexOf("clef"))
            // Both staves start with their own clef: the late lower staff keeps its bass clef.
            val clefs = (first.getElementsByTagName("attributes").item(0) as org.w3c.dom.Element).getElementsByTagName("clef")
            val signs =
                (0 until clefs.length).associate {
                    (clefs.item(it) as org.w3c.dom.Element).let { c ->
                        c.getAttribute("number").ifEmpty { "1" } to
                            c.getElementsByTagName("sign").item(0).textContent
                    }
                }
            assertEquals(part.getAttribute("id"), mapOf("1" to "G", "2" to "F"), signs)
        }
        // Practice still reads the original; the prepared copy plays the same.
        val original = PerformanceScore.parse(nested)!!
        val copy = PerformanceScore.parse(prepared)!!
        for (h in HandSelection.entries) assertEquals(original.events(h), copy.events(h))
        // Scores whose staves are already declared up front are passed through untouched.
        File(fixtures, "complex/scores").listFiles()!!.filter { it.name != "synthetic-nested-repeats.musicxml" }.forEach { f ->
            val xml = f.readText()
            assertTrue(f.name, RendererXml.prepare(xml) === xml)
        }
        val missing =
            tempos(
                "120",
                "120",
            ).replace(
                "<note><pitch><step>D",
                "<note><pitch><step>D</step><octave>3</octave></pitch><duration>4</duration><staff>2</staff></note><attributes><staves>2</staves></attributes><note><pitch><step>D",
            )
        assertTrue(RendererXml.prepare(missing).contains("<divisions>1</divisions><staves>2</staves>"))
    }

    private fun r(v: Double) = (v * 1e6).roundToLong() / 1e6

    private fun JsonObject.d(k: String) = r(getValue(k).jsonPrimitive.double)

    private fun JsonObject.i(k: String) = getValue(k).jsonPrimitive.int

    private fun wireJson(e: JsonElement): Map<String, Any> {
        val o = e.jsonObject
        val out = linkedMapOf<String, Any>("quarter" to o.d("quarter"), "measure" to o.i("measure"), "beat" to o.d("beat"))
        out["occurrence"] = o["occurrence"]?.jsonPrimitive?.int ?: 1
        out["pitches"] = o.getValue("pitches").jsonArray.map { it.jsonPrimitive.int }
        out["graces"] = o["graces"]?.jsonArray?.map { it.jsonPrimitive.int }.orEmpty()
        out["ornaments"] = o["ornaments"]?.jsonArray?.map { it.jsonPrimitive.int }.orEmpty()
        out["arpeggio"] = o["arpeggio"]?.jsonPrimitive?.boolean ?: false
        return out
    }

    private fun wireEvent(e: ExpectedEvent): Map<String, Any> =
        linkedMapOf(
            "quarter" to r(e.quarter),
            "measure" to e.measure,
            "beat" to r(e.beat),
            "occurrence" to e.occurrence,
            "pitches" to e.pitches,
            "graces" to e.graces,
            "ornaments" to e.ornaments,
            "arpeggio" to e.arpeggio,
        )
}
