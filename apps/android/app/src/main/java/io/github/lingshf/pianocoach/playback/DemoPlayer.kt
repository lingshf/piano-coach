package io.github.lingshf.pianocoach.playback

import kotlinx.coroutines.delay
import pianocoach.practice.Section
import pianocoach.score.ExpectedEventBuilder.MeiIndex
import pianocoach.score.ExpectedEventBuilder.TimemapEntry
import pianocoach.score.HandSelection
import pianocoach.score.PerformanceScore
import pianocoach.score.PlayedMeasure
import pianocoach.score.TempoPoint

/**
 * A note command for the synth or a highlight change, at [atMs] from the demo start. [measure] is
 * the id of the measure the demo is in then, also through rests and silent measures.
 */
data class DemoStep(val atMs: Long, val on: List<Int>, val off: List<Int>, val sounding: Set<String>, val measure: String? = null)

/**
 * Playback context: turns the score timemap into a timed list of synth commands and highlighted
 * note ids. It never touches Practice; demo playback is never a pass.
 */
object DemoSchedule {
    fun build(
        timemap: List<TimemapEntry>,
        mei: MeiIndex,
        pitches: Map<String, Int>,
        hands: HandSelection,
        tempoFactor: Double = 1.0,
        fromMeasure: Int? = null,
        toMeasure: Int? = null,
    ): List<DemoStep> {
        fun keep(id: String): Boolean {
            val n = mei.notes[id] ?: return false
            if (n.staff !in hands.staves) return false
            if (fromMeasure != null && n.measureNumber < fromMeasure) return false
            if (toMeasure != null && n.measureNumber > toMeasure) return false
            return true
        }
        val numberOf = mei.notes.values.associate { it.measureId to it.measureNumber } + mei.measureNumbers

        fun startsMeasure(e: TimemapEntry): Boolean {
            val id = e.measureOn ?: return false
            val n = numberOf[id] ?: return fromMeasure == null && toMeasure == null
            return (fromMeasure == null || n >= fromMeasure) && (toMeasure == null || n <= toMeasure)
        }
        val entries = timemap.sortedBy { it.tstampMs }
        val firstOn = entries.firstOrNull { e -> e.on.any(::keep) } ?: return emptyList()
        val start = firstOn.tstampMs
        val end = entries.last { e -> e.on.any(::keep) || e.off.any(::keep) }.tstampMs
        // The position starts in the first note's measure, even when the demo skips a leading rest.
        var measure = firstOn.on.firstNotNullOfOrNull { id -> mei.notes[id]?.takeIf { keep(id) }?.measureId }
        val sounding = LinkedHashSet<String>()
        val steps = ArrayList<DemoStep>()
        for (e in entries) {
            if (e.tstampMs < start || e.tstampMs > end) continue
            val offIds = e.off.filter(::keep)
            val onIds = e.on.filter(::keep)
            val boundary = e.tstampMs > start && startsMeasure(e)
            if (offIds.isEmpty() && onIds.isEmpty() && !boundary) continue
            if (boundary) measure = e.measureOn
            sounding.removeAll(offIds.toSet())
            sounding.addAll(onIds)
            steps +=
                DemoStep(
                    atMs = ((e.tstampMs - start) / tempoFactor).toLong(),
                    // Tie continuations sound on but are not struck again.
                    on = onIds.filter { mei.notes[it]?.tieEnd != true }.mapNotNull { pitches[it] },
                    // A tie continues the sound: do not release a pitch whose tie continuation starts now.
                    off =
                        offIds
                            .filter { id -> onIds.none { mei.notes[it]?.tieEnd == true && pitches[it] == pitches[id] } }
                            .mapNotNull { pitches[it] },
                    sounding = sounding.toSet(),
                    measure = measure,
                )
        }
        return steps
    }

    /**
     * The demo of a score in performance order (R8): each [played] measure sounds the notes Verovio
     * engraved in its written measure, moved to its performance quarter and timed by [tempoMap]. The
     * section runs as R8.10 says: from measure `from` at its `fromOccurrence` to the first `to` after it.
     */
    fun build(
        timemap: List<TimemapEntry>,
        mei: MeiIndex,
        pitches: Map<String, Int>,
        hands: HandSelection,
        played: List<PlayedMeasure>,
        tempoMap: List<TempoPoint>,
        tempoFactor: Double = 1.0,
        section: Section? = null,
    ): List<DemoStep> {
        val (first, last) = range(played, section) ?: return emptyList()
        val start = HashMap<String, Double>()
        timemap.forEach { e -> e.measureOn?.let { start.putIfAbsent(it, e.qstamp) } }
        // Each note's written start and end, once even if Verovio has repeated the measure.
        val onAt = LinkedHashMap<String, Double>()
        val offAt = HashMap<String, Double>()
        // Verovio's order of notes at one time, kept so the commands come in the same order.
        val onRank = HashMap<String, Int>()
        val offRank = HashMap<String, Int>()
        for (e in timemap.sortedBy { it.qstamp }) {
            e.on.forEach { onAt.putIfAbsent(it, e.qstamp) }
            e.off.forEach { id -> if (onAt[id]?.let { it <= e.qstamp } == true) offAt.putIfAbsent(id, e.qstamp) }
            e.on.forEach { onRank.putIfAbsent(it, onRank.size) }
            e.off.forEach { offRank.putIfAbsent(it, offRank.size) }
        }
        val byMeasure = onAt.keys.filter { id -> mei.notes[id]?.let { it.staff in hands.staves } == true }.groupBy { mei.notes.getValue(it).measureId }

        class Action(val q: Double, val id: String, val on: Boolean)
        val actions = ArrayList<Action>()
        val bounds = ArrayList<Pair<Double, String>>()
        for (pm in played.subList(first, last + 1)) {
            val id = mei.measureOrder.getOrNull(pm.index) ?: continue
            // Silent measures are still followed (R8.11).
            bounds += pm.quarter to id
            val shift = pm.quarter - (start[id] ?: continue)
            for (note in byMeasure[id].orEmpty()) {
                actions += Action(onAt.getValue(note) + shift, note, true)
                offAt[note]?.let { actions += Action(it + shift, note, false) }
            }
        }
        val firstOn = actions.filter { it.on }.minOfOrNull { it.q } ?: return emptyList()
        // The demo runs to the end of its last measure, trailing rests included.
        val end = maxOf(actions.maxOf { it.q }, played[last].let { it.quarter + it.length })

        fun key(q: Double) = Math.round(q * 1e6)
        val times = (actions.map { key(it.q) } + bounds.map { key(it.first) } + key(end)).filter { it in key(firstOn)..key(end) }.toSortedSet()
        val at = actions.groupBy { key(it.q) }
        val boundAt = bounds.associate { key(it.first) to it.second }
        val t0 = PerformanceScore.timeMs(tempoMap, firstOn)
        var measure = bounds.lastOrNull { key(it.first) <= key(firstOn) }?.second
        val sounding = LinkedHashSet<String>()
        val steps = ArrayList<DemoStep>()
        for (k in times) {
            val here = at[k].orEmpty().sortedBy { if (it.on) onRank[it.id] else offRank[it.id] }
            val onIds = here.filter { it.on }.map { it.id }
            val offIds = here.filter { !it.on }.map { it.id }
            val boundary = k > key(firstOn) && k < key(end) && k in boundAt
            if (boundary) measure = boundAt.getValue(k)
            sounding.removeAll(offIds.toSet())
            sounding.addAll(onIds)
            steps +=
                DemoStep(
                    atMs = ((PerformanceScore.timeMs(tempoMap, k / 1e6) - t0) / tempoFactor).toLong(),
                    on = onIds.filter { mei.notes[it]?.tieEnd != true }.mapNotNull { pitches[it] },
                    off =
                        offIds
                            .filter { id -> onIds.none { mei.notes[it]?.tieEnd == true && pitches[it] == pitches[id] } }
                            .mapNotNull { pitches[it] },
                    sounding = sounding.toSet(),
                    measure = measure,
                )
        }
        return steps
    }

    /** The first and last index in [played] of [section] (R8.10), or null if it is not played. */
    fun range(
        played: List<PlayedMeasure>,
        section: Section?,
    ): Pair<Int, Int>? {
        if (played.isEmpty()) return null
        section ?: return 0 to played.lastIndex
        val first =
            played.indexOfFirst { it.measure == section.from && it.occurrence == section.fromOccurrence }.takeIf { it >= 0 }
                ?: played.indexOfFirst { it.measure >= section.from }.takeIf { it >= 0 }
                ?: return null
        var last = (first until played.size).firstOrNull { played[it].measure == section.to }
        if (last == null) last = (first until played.size).lastOrNull { played[it].measure <= section.to } ?: return null
        return first to last
    }
}

/**
 * Plays a [DemoStep] list through [synth]; cancel the coroutine to stop. [onStep] gets each step's
 * sounding notes and measure, and finally nothing.
 */
class DemoPlayer(private val synth: Synth) {
    suspend fun play(steps: List<DemoStep>, onStep: (sounding: Set<String>, measure: String?) -> Unit) {
        val t0 = System.nanoTime()
        try {
            for (step in steps) {
                val wait = step.atMs - (System.nanoTime() - t0) / 1_000_000
                if (wait > 0) delay(wait)
                step.off.forEach(synth::noteOff)
                step.on.forEach { synth.noteOn(it, 80) }
                onStep(step.sounding, step.measure)
            }
            delay(600)
        } finally {
            synth.allNotesOff()
            onStep(emptySet(), null)
        }
    }
}
