package pianocoach.practice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.w3c.dom.Element
import pianocoach.score.Fingering
import pianocoach.score.HandSelection
import pianocoach.score.PerformanceScore
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.math.roundToLong

/**
 * Every score the app bundles is played through in wait mode with each hand choice, feeding exactly
 * the expected notes of each onset (chords together, tied notes held, never struck again): the
 * cursor must reach the last onset with nothing unplayable or tied in.
 */
class BundledScoresPlayThroughTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../../fixtures")

    /** The same files `app/build.gradle.kts` syncs into the app's `scores/` assets. */
    private val bundled: List<File> =
        (
            listOf(File(fixtures, "scores"), File(fixtures, "library/scores"), File(fixtures, "../apps/android/scores"))
                .flatMap { dir -> dir.listFiles()!!.filter { it.name.endsWith(".musicxml") } } +
                listOf("fur-elise", "chopin-nocturne-op9-no2", "satie-gymnopedie-1").map { File(fixtures, "complex/scores/$it.musicxml") }
        ).sortedBy { it.path }

    @Test
    fun everyBundledScorePlaysToItsLastOnsetWithEachHandChoice() {
        assertTrue("the library is bundled", bundled.size >= 40)
        val stuck =
            bundled.flatMap { file ->
                val raw = file.readText()
                // Read as the app loads it: with the suggested fingering drawn in (ScoreEngine.drawn).
                val score =
                    PerformanceScore.parse(Fingering.decorate(raw, emptyMap(), true))
                        ?: return@flatMap listOf("${file.name}: not readable for practice")
                val tiedIn = tiedInNotes(raw)
                HandSelection.values().mapNotNull { hands -> playThrough(file.name, score, hands, tiedIn) }
            }
        assertEquals("stuck scores", emptyList<String>(), stuck)
    }

    private fun playThrough(
        name: String,
        score: PerformanceScore,
        hands: HandSelection,
        tiedIn: Set<Triple<Int, Long, Int>>,
    ): String? {
        val events = score.events(hands)
        if (events.isEmpty()) return if (hands == HandSelection.BOTH) "$name/$hands: no events" else null
        events.forEachIndexed { i, e ->
            val at = "$name/$hands event $i (m${e.measure} beat ${e.beat})"
            if (e.pitches.isEmpty()) return "$at: no pitches"
            if (e.pitches.toSet().size != e.pitches.size) return "$at: a pitch twice ${e.pitches}"
            if (e.pitches.any { it !in 21..108 }) return "$at: off the keyboard ${e.pitches}"
            e.pitches.firstOrNull { Triple(e.measure, key(e.beat - 1), it) in tiedIn }?.let { return "$at: $it is tied in" }
        }
        val session = PracticeSession(events, goal = 1)
        var t = 0L
        try {
            events.forEachIndexed { i, e ->
                val before = session.cursor
                e.pitches.forEach { session.play(it, t++) }
                if (i < events.lastIndex && session.cursor != before + 1) {
                    return "$name/$hands: stuck at event $i (m${e.measure} beat ${e.beat}) ${e.pitches}"
                }
            }
        } catch (e: Exception) {
            return "$name/$hands: $e"
        }
        return if (session.finished && session.report(t).completedEvents == events.size) null else "$name/$hands: did not finish"
    }

    private fun key(quarters: Double) = (quarters * 960).roundToLong()

    /**
     * Notes only continued by a tie (not struck again by another voice), as (written measure, quarters into it, MIDI), read from the MusicXML
     * independently of [PerformanceScore]: they already sound and must never be asked for.
     */
    private fun tiedInNotes(xml: String): Set<Triple<Int, Long, Int>> {
        val factory =
            DocumentBuilderFactory.newInstance().apply {
                setFeature("http://apache.org/xml/features/nonvalidating/load-external-dtd", false)
            }
        val doc = factory.newDocumentBuilder().parse(xml.byteInputStream())
        val tied = HashSet<Triple<Int, Long, Int>>()
        val struck = HashSet<Triple<Int, Long, Int>>()
        val parts = doc.getElementsByTagName("part")
        for (p in 0 until parts.length) {
            var divisions = 1.0
            for (m in (parts.item(p) as Element).kids("measure")) {
                val number = m.getAttribute("number").toIntOrNull() ?: continue
                var cursor = 0.0
                var last = 0.0
                for (c in m.kids()) {
                    when (c.tagName) {
                        "attributes" ->
                            c
                                .kid("divisions")
                                ?.textContent
                                ?.trim()
                                ?.toDoubleOrNull()
                                ?.let { divisions = it }
                        "backup" -> cursor -= c.duration() / divisions
                        "forward" -> cursor += c.duration() / divisions
                        "note" -> {
                            val chord = c.kid("chord") != null
                            val grace = c.kid("grace") != null
                            val onset = if (chord) last else cursor
                            if (!chord) last = cursor
                            if (!grace && !chord) cursor += c.duration() / divisions
                            val tiedStop =
                                c.kids("tie").any { it.getAttribute("type") == "stop" } ||
                                    c.kid("notations")?.kids("tied")?.any { it.getAttribute("type") == "stop" } == true
                            val pitch = c.kid("pitch")
                            if (pitch != null && !grace) (if (tiedStop) tied else struck) += Triple(number, key(onset), midi(pitch))
                        }
                    }
                }
            }
        }
        // Another voice may strike the same key where a tie ends; matching-rules (expected events) asks for that attack.
        return tied - struck
    }

    private fun Element.kids(name: String? = null): List<Element> =
        (0 until childNodes.length).mapNotNull { childNodes.item(it) as? Element }.filter { name == null || it.tagName == name }

    private fun Element.kid(name: String) = kids(name).firstOrNull()

    private fun Element.duration() = kid("duration")?.textContent?.trim()?.toDoubleOrNull() ?: 0.0

    private fun midi(pitch: Element): Int {
        val step = "C D EF G A B".indexOf(pitch.kid("step")!!.textContent.trim())
        val alter =
            pitch
                .kid("alter")
                ?.textContent
                ?.trim()
                ?.toDouble()
                ?.toInt() ?: 0
        val octave =
            pitch
                .kid("octave")!!
                .textContent
                .trim()
                .toInt()
        return 12 * (octave + 1) + step + alter
    }
}
