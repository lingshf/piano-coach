package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.playback.DemoSchedule
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreInfo
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.practice.Section
import pianocoach.score.ExpectedEventBuilder
import pianocoach.score.ExpectedEventBuilder.MeiIndex
import pianocoach.score.ExpectedEventBuilder.MeiNote
import pianocoach.score.ExpectedEventBuilder.TimemapEntry
import pianocoach.score.HandSelection
import pianocoach.score.PerformanceScore
import java.io.File

/** AN16: R8 events and demo in performance order, joined to Verovio's written-order engraving. */
class PerformanceOrderTest {
    private val scores = listOf("c-major-scale", "minuet-in-g", "ode-to-joy", "twinkle")

    private fun withPerformance(name: String): LoadedScore {
        val base = fixtureScore(name)
        val performance = PerformanceScore.parse(File(fixturesDir, "scores/$name.musicxml").readText())!!
        return LoadedScore(base.info, base.timemap, base.mei, base.pitches, performance)
    }

    @Test
    fun straightScoresKeepTheirVerovioEventsNotesAndDemo() {
        for (name in scores) {
            val r8 = withPerformance(name)
            val r1 = fixtureScore(name)
            assertTrue(name, r8.performance!!.linear)
            for (hands in HandSelection.entries) {
                assertEquals("$name/$hands", r1.events(hands), r8.events(hands).map { it.copy(measureIndex = -1) })
                val old = DemoSchedule.build(r1.timemap, r1.mei, r1.pitches, hands, 1.0, 2, 3)
                val new = DemoSchedule.build(r8.timemap, r8.mei, r8.pitches, hands, r8.played!!, r8.tempoMap, 1.0, Section(2, 3))
                assertEquals(
                    "$name/$hands",
                    old.map { listOf(it.on, it.off, it.sounding, it.measure) },
                    new.map { listOf(it.on, it.off, it.sounding, it.measure) },
                )
                old.zip(new).forEach { (a, b) -> assertEquals("$name/$hands", a.atMs.toDouble(), b.atMs.toDouble(), 1.0) }
            }
        }
    }

    /** Two whole notes played twice (a backward repeat), at 120 then 60 BPM from measure 2. */
    private val repeated =
        """
        <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
        <part id="P1">
          <measure number="1"><attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
            <sound tempo="120"/><note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note></measure>
          <measure number="2"><sound tempo="60"/><note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note>
            <barline location="right"><repeat direction="backward"/></barline></measure>
        </part></score-partwise>
        """.trimIndent()

    /** What Verovio gives for [repeated]: each measure once, in written order. */
    private fun repeatedScore(): LoadedScore {
        val mei =
            MeiIndex(
                notes = mapOf("n1" to MeiNote(1, "m1", 1, false), "n2" to MeiNote(1, "m2", 2, false)),
                measureNumbers = mapOf("m1" to 1, "m2" to 2),
                measureOrder = listOf("m1", "m2"),
            )
        val timemap =
            listOf(
                TimemapEntry(0.0, listOf("n1"), "m1", 0.0, tempo = 120.0),
                TimemapEntry(4.0, listOf("n2"), "m2", 2000.0, off = listOf("n1"), tempo = 60.0),
                TimemapEntry(8.0, emptyList(), null, 6000.0, off = listOf("n2")),
            )
        return LoadedScore(ScoreInfo("r.musicxml", "r"), timemap, mei, mapOf("n1" to 60, "n2" to 62), PerformanceScore.parse(repeated))
    }

    @Test
    fun repeatsAreLinkedToTheirEngravedNotesEachTimeTheyArePlayed() {
        val score = repeatedScore()
        val events = score.events(HandSelection.BOTH)
        assertEquals(listOf(1 to 1, 2 to 1, 1 to 2, 2 to 2), events.map { it.measure to it.occurrence })
        assertEquals(listOf(0.0, 4.0, 8.0, 12.0), events.map { it.quarter })
        assertEquals(listOf("n1", "n2", "n1", "n2"), events.flatMap { it.noteIds })
        // Following works from the written measure even for an event without engraved notes.
        assertEquals("m2", score.measureIdOf(events[3].copy(noteIds = emptyList())))
        assertEquals(mapOf(1 to 4.0, 2 to 4.0), score.measureQuarters)
        assertEquals(1..2, score.measures)
        assertEquals(2, score.occurrences(1))
    }

    @Test
    fun theDemoPlaysTheRepeatAtTheTempoMapAndASectionStartsAtItsPass() {
        val score = repeatedScore()
        val all = DemoSchedule.build(score.timemap, score.mei, score.pitches, HandSelection.BOTH, score.played!!, score.tempoMap)
        val struck = all.filter { it.on.isNotEmpty() }
        assertEquals(listOf(60, 62, 60, 62), struck.flatMap { it.on })
        // 4 quarters at 120 BPM = 2 s; measure 2 at 60 BPM = 4 s.
        assertEquals(listOf(0L, 2000L, 6000L, 8000L), struck.map { it.atMs })
        assertEquals(listOf("m1", "m2", "m1", "m2"), struck.map { it.measure })
        assertEquals(12000L, all.last().atMs)
        assertTrue(all.last().sounding.isEmpty())

        val second = DemoSchedule.build(score.timemap, score.mei, score.pitches, HandSelection.BOTH, score.played!!, score.tempoMap, 2.0, Section(1, 2, 2))
        assertEquals(listOf(60, 62), second.flatMap { it.on })
        assertEquals(listOf(0L, 1000L), second.filter { it.on.isNotEmpty() }.map { it.atMs })
        assertEquals(Section(1, 2, 2).select(score.events(HandSelection.BOTH)).map { it.quarter }, listOf(8.0, 12.0))
    }

    @Test
    fun onlyThePianoPartsStavesAreHands() {
        val mei =
            ExpectedEventBuilder.parseMei(
                """
                <mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score>
                <scoreDef><staffGrp><staffDef n="1"/><staffGrp><staffDef n="2"/><staffDef n="3"/></staffGrp></staffGrp></scoreDef>
                <section><measure xml:id="m1" n="1">
                  <staff n="1"><layer><note xml:id="v"/></layer></staff>
                  <staff n="2"><layer><note xml:id="r"/></layer></staff>
                  <staff n="3"><layer><note xml:id="l"/></layer></staff>
                </measure></section></score></mdiv></body></music></mei>
                """.trimIndent(),
            )
        assertEquals(mapOf("v" to 0, "r" to 1, "l" to 2), mei.notes.mapValues { it.value.staff })
        assertEquals(listOf("m1"), mei.measureOrder)
    }

    /** A complex fixture with Verovio 6.4.1's real output for it (exported once, in test resources). */
    private fun nativeScore(
        name: String,
        partId: Boolean = true,
    ): LoadedScore {
        fun res(ext: String) = javaClass.getResource("/verovio-native/$name.$ext")!!.readText()
        val performance = PerformanceScore.parse(File(fixturesDir, "complex/scores/$name.musicxml").readText())!!
        return LoadedScore(
            ScoreInfo("$name.musicxml", name),
            ExpectedEventBuilder.parseTimemap(res("timemap.json")),
            ExpectedEventBuilder.parseMei(res("mei"), performance.pianoPartId.takeIf { partId }),
            ExpectedEventBuilder.parsePitchMap(res("pitches.json")),
            performance,
        )
    }

    private fun LoadedScore.linkedPitches(event: pianocoach.score.ExpectedEvent) =
        event.noteIds
            .map { pitches.getValue(it) }
            .distinct()
            .sorted()

    @Test
    fun aSingleStaffPianoAfterAnotherPartIsTheRightHand() {
        for (partId in listOf(true, false)) {
            val score = nativeScore("synthetic-single-staff", partId)
            val events = score.events(HandSelection.RIGHT)
            assertTrue(events.isNotEmpty())
            events.forEach { assertEquals("$partId ${it.measure}/${it.beat}", it.pitches, score.linkedPitches(it)) }
            assertEquals(events.map { it.pitches }, score.events(HandSelection.BOTH).map { it.pitches })
            assertTrue(score.events(HandSelection.LEFT).isEmpty())
        }
    }

    @Test
    fun everyPitchOfAnArpeggioIsLinkedWithoutTakingOtherEventsNotes() {
        val score = nativeScore("synthetic-ds-coda")
        for (hands in HandSelection.entries) {
            val events = score.events(hands)
            events.forEach { assertEquals("$hands ${it.measure}/${it.beat}", it.pitches, score.linkedPitches(it)) }
            if (hands != HandSelection.LEFT) assertTrue(hands.name, events.any { e -> e.arpeggio })
            // A note is only ever linked to plays of its own written measure.
            events.flatMap { e -> e.noteIds.map { it to e.measureIndex } }.groupBy({ it.first }, { it.second }).forEach { (id, at) ->
                assertEquals(id, 1, at.distinct().size)
            }
        }
        assertEquals(listOf(48, 60, 64, 67), score.events(HandSelection.BOTH).first { it.arpeggio }.pitches)
    }

    @Test
    fun crossStaffNotesAndPrincipalNotesDelayedAfterGraceNotesAreLinked() {
        val xml =
            """
            <score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>2</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>
            <note><grace/><pitch><step>F</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
            <note><pitch><step>C</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><staff>1</staff></note>
            <note><pitch><step>D</step><octave>5</octave></pitch><duration>2</duration><voice>1</voice><staff>1</staff></note>
            <note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
            <backup><duration>8</duration></backup>
            <note><pitch><step>G</step><octave>4</octave></pitch><duration>2</duration><voice>2</voice><staff>1</staff></note>
            <note><pitch><step>C</step><octave>3</octave></pitch><duration>6</duration><voice>2</voice><staff>2</staff></note>
            </measure></part></score-partwise>
            """.trimIndent()
        // Verovio keeps the G in the lower staff's layer, drawn on the upper one, and delays the C after the grace F.
        val mei =
            ExpectedEventBuilder.parseMei(
                """
                <mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score><section>
                <measure xml:id="m1" n="1">
                  <staff n="1"><layer><note xml:id="g" grace="unacc"/><note xml:id="c5"/><note xml:id="d5"/><note xml:id="e5"/></layer></staff>
                  <staff n="2"><layer><chord xml:id="ch" staff="1"><note xml:id="g4"/></chord><note xml:id="c3"/></layer></staff>
                </measure></section></score></mdiv></body></music></mei>
                """.trimIndent(),
            )
        val timemap =
            listOf(
                TimemapEntry(0.0, listOf("g", "g4", "c3"), "m1"),
                TimemapEntry(0.5, listOf("c5"), null),
                TimemapEntry(1.0, listOf("d5"), null),
                TimemapEntry(2.0, listOf("e5"), null),
            )
        val pitches = mapOf("g" to 65, "c5" to 72, "d5" to 74, "e5" to 76, "g4" to 67, "c3" to 48)
        val score = LoadedScore(ScoreInfo("x.musicxml", "x"), timemap, mei, pitches, PerformanceScore.parse(xml))
        assertEquals(
            listOf(listOf("c5", "g4"), listOf("d5"), listOf("e5")),
            score.events(HandSelection.RIGHT).map { e -> e.noteIds.sorted() },
        )
        assertEquals(listOf(listOf("c3")), score.events(HandSelection.LEFT).map { it.noteIds })
    }

    @Test
    fun trailingRestMeasuresAreFollowedAndPlayedToTheirEnd() {
        val xml =
            """
            <score-partwise><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions></attributes><sound tempo="120"/>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration></note></measure>
            <measure number="2"><note><rest/><duration>4</duration></note></measure>
            <measure number="3"><note><rest/><duration>4</duration></note></measure></part></score-partwise>
            """.trimIndent()
        val p = PerformanceScore.parse(xml)!!
        val mei = MeiIndex(mapOf("n1" to MeiNote(1, "m1", 1, false)), mapOf("m1" to 1, "m2" to 2, "m3" to 3), listOf("m1", "m2", "m3"))
        val times =
            listOf(
                TimemapEntry(0.0, listOf("n1"), "m1", 0.0),
                TimemapEntry(4.0, emptyList(), "m2", 2000.0, off = listOf("n1")),
                TimemapEntry(8.0, emptyList(), "m3", 4000.0),
            )
        for (factor in listOf(1.0, 0.5)) {
            val steps = DemoSchedule.build(times, mei, mapOf("n1" to 60), HandSelection.RIGHT, p.measures, p.tempoMap, factor)
            assertEquals(
                listOf(0L to "m1", (2000 / factor).toLong() to "m2", (4000 / factor).toLong() to "m3", (6000 / factor).toLong() to "m3"),
                steps.map {
                    it.atMs to
                        it.measure
                },
            )
            assertTrue(steps.last().sounding.isEmpty())
        }
        // A section ending before the rests stops at the end of its last measure.
        val one = DemoSchedule.build(times, mei, mapOf("n1" to 60), HandSelection.RIGHT, p.measures, p.tempoMap, 1.0, Section(1, 1))
        assertEquals(listOf(0L to "m1", 2000L to "m1"), one.map { it.atMs to it.measure })
    }
}
