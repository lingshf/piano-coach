package io.github.lingshf.pianocoach.playback

import kotlinx.coroutines.delay
import pianocoach.score.ExpectedEventBuilder.MeiIndex
import pianocoach.score.ExpectedEventBuilder.TimemapEntry
import pianocoach.score.HandSelection

/** A note command for the synth or a highlight change, at [atMs] from the demo start. */
data class DemoStep(val atMs: Long, val on: List<Int>, val off: List<Int>, val sounding: Set<String>)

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
        val entries = timemap.sortedBy { it.tstampMs }
        val inRange = entries.filter { e -> e.on.any(::keep) || e.off.any(::keep) }
        if (inRange.isEmpty()) return emptyList()
        val start = inRange.first { e -> e.on.any(::keep) }.tstampMs
        val sounding = LinkedHashSet<String>()
        val steps = ArrayList<DemoStep>()
        for (e in inRange) {
            if (e.tstampMs < start) continue
            val offIds = e.off.filter(::keep)
            val onIds = e.on.filter(::keep)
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
                )
        }
        return steps
    }
}

/** Plays a [DemoStep] list through [synth]; cancel the coroutine to stop. */
class DemoPlayer(private val synth: Synth) {
    suspend fun play(steps: List<DemoStep>, onHighlight: (Set<String>) -> Unit) {
        val t0 = System.nanoTime()
        try {
            for (step in steps) {
                val wait = step.atMs - (System.nanoTime() - t0) / 1_000_000
                if (wait > 0) delay(wait)
                step.off.forEach(synth::noteOff)
                step.on.forEach { synth.noteOn(it, 80) }
                onHighlight(step.sounding)
            }
            delay(600)
        } finally {
            synth.allNotesOff()
            onHighlight(emptySet())
        }
    }
}
