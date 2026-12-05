package pianocoach.practice

import pianocoach.score.ExpectedEvent
import pianocoach.score.PerformanceScore
import pianocoach.score.PlayedMeasure
import pianocoach.score.TempoPoint
import kotlin.math.ceil

/** A count-in click at [timeMs] song time (R14.3). */
data class CountInClick(
    val timeMs: Double,
    val accent: Boolean,
)

/** A metronome click on a quarter of a played measure, at [timeMs] song time (R14.4). */
data class MetronomeClick(
    val measure: Int,
    val occurrence: Int,
    val quarter: Double,
    val timeMs: Double,
    val accent: Boolean,
)

/** The count-in and metronome clicks of a section at a tempo (R14). */
data class MetronomePlan(
    val countInBeats: Int,
    val beatMs: Double,
    val firstEventMs: Double,
    val countIn: List<CountInClick>,
    val clicks: List<MetronomeClick>,
)

/** R14: count-in length and click times; clicks are never graded. */
object Metronome {
    private const val EPS = 1e-6

    /** The played measure (index into [measures]) containing [quarter], or -1. */
    private fun measureAt(
        measures: List<PlayedMeasure>,
        quarter: Double,
    ): Int = measures.indexOfLast { it.quarter <= quarter + EPS }

    private fun quarters(length: Double) = ceil(length - EPS).toInt().coerceAtLeast(1)

    /**
     * R14.2: the first played measure's length in quarters, rounded up, or the next one's when the first
     * is shorter (a pickup); at least 2. [events] are the section's for the chosen hands.
     */
    fun countInBeats(
        events: List<ExpectedEvent>,
        measures: List<PlayedMeasure>,
    ): Int {
        require(events.isNotEmpty()) { "section has no expected events" }
        val i = measureAt(measures, events.first().quarter)
        if (i < 0) return 4
        val first = measures[i].length
        // Only a measure of the section's played range (R14.1) can stand in for a pickup.
        val last = measureAt(measures, events.last().quarter)
        val next = if (i + 1 <= last) measures[i + 1].length else null
        val length = if (next != null && first < next - EPS) next else first
        return quarters(length).coerceAtLeast(2)
    }

    /** R14.2–R14.4 for the section's [events] (chosen hands) at [tempoPercent] of [tempoMap]. */
    fun plan(
        events: List<ExpectedEvent>,
        measures: List<PlayedMeasure>,
        tempoMap: List<TempoPoint>,
        tempoPercent: Int,
    ): MetronomePlan {
        val beats = countInBeats(events, measures)
        val q0 = events.first().quarter
        val beatMs = 60000.0 / (PerformanceScore.bpmAt(tempoMap, q0) * tempoPercent / 100.0)
        val firstEventMs = beats * beatMs
        val t0 = PerformanceScore.timeMs(tempoMap, q0)
        val from = measureAt(measures, q0)
        val to = measureAt(measures, events.last().quarter)
        val clicks =
            if (from < 0 || to < from) {
                emptyList()
            } else {
                (from..to).flatMap { i ->
                    val m = measures[i]
                    (0 until quarters(m.length))
                        .map { k -> k to m.quarter + k }
                        .filter { (_, q) -> q >= q0 - EPS }
                        .map { (k, q) ->
                            MetronomeClick(
                                m.measure,
                                m.occurrence,
                                q,
                                firstEventMs + (PerformanceScore.timeMs(tempoMap, q) - t0) * 100.0 / tempoPercent,
                                k == 0,
                            )
                        }
                }
            }
        return MetronomePlan(beats, beatMs, firstEventMs, List(beats) { CountInClick(it * beatMs, it == 0) }, clicks)
    }
}
