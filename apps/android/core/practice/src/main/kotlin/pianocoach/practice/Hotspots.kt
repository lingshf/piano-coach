package pianocoach.practice

import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection

/**
 * Mistake hotspots (R10): the measures where most wrong notes fall, for one session or summed over a
 * profile's saved sessions, and the section that practises them. Read from wrong-note counts only;
 * they never change grading, stars or a saved report.
 */
object Hotspots {
    const val MAX = 3

    /** The longest section, in written measures, that covers all hotspots; longer ones take the worst only. */
    const val MAX_SECTION_MEASURES = 8

    /** Where [Hotspots.section] sends practice: the hands to use and the section. */
    data class Target(
        val hands: HandSelection,
        val section: Section,
    )

    /** Every session's counts added per written measure, in ascending measure order. */
    fun sum(sessions: List<List<MeasureErrors>>): List<MeasureErrors> =
        sessions
            .flatten()
            .groupBy { it.measure }
            .map { (measure, counts) -> MeasureErrors(measure, counts.sumOf { it.errors }) }
            .sortedBy { it.measure }

    /** The counts of every saved session of [scoreId] in [entries] (one profile's), any hands, section or mode. */
    fun cumulative(
        entries: List<HistoryEntry>,
        scoreId: String,
    ): List<MeasureErrors> = sum(entries.filter { it.scoreId == scoreId }.mapNotNull { it.measureMistakes })

    /** The written measures of [events], ascending (R10.4 with both hands' events). */
    fun measures(events: List<ExpectedEvent>): List<Int> = events.map { it.measure }.distinct().sorted()

    /**
     * Up to [MAX] measures of [pieceMeasures] with at least one mistake in [counts], most first and
     * the lower measure first on a tie.
     */
    fun rank(
        counts: List<MeasureErrors>,
        pieceMeasures: Collection<Int>,
    ): List<MeasureErrors> {
        val piece = pieceMeasures.toSet()
        return sum(listOf(counts))
            .filter { it.errors >= 1 && it.measure in piece }
            .sortedWith(compareByDescending<MeasureErrors> { it.errors }.thenBy { it.measure })
            .take(MAX)
    }

    /**
     * The section for "Practise these measures" (R10.7), or null when there is none: [hands] unless a
     * hotspot has no event for them, then both hands; the hotspots' span with one measure of context
     * each side, or the worst measure's when that is longer than [MAX_SECTION_MEASURES].
     */
    fun section(
        hotspots: List<MeasureErrors>,
        hands: HandSelection,
        eventsOf: (HandSelection) -> List<ExpectedEvent>,
    ): Target? {
        if (hotspots.isEmpty()) return null
        val wanted = hotspots.map { it.measure }
        val chosen = eventsOf(hands).map { it.measure }.toSet()
        val used = if (chosen.containsAll(wanted)) hands else HandSelection.BOTH
        val events = if (used == hands) eventsOf(hands) else eventsOf(HandSelection.BOTH)
        val m = measures(events)
        if (m.isEmpty()) return null

        fun span(
            lo: Int,
            hi: Int,
        ): Section {
            val from = m.lastOrNull { it < lo } ?: m.first()
            val to = m.firstOrNull { it > hi } ?: m.last()
            return Section(from, to)
        }
        var section = span(wanted.min(), wanted.max())
        if (m.count { it in section.from..section.to } > MAX_SECTION_MEASURES) section = span(wanted.first(), wanted.first())
        if (section.select(events).isEmpty()) return null
        return Target(used, section)
    }
}
