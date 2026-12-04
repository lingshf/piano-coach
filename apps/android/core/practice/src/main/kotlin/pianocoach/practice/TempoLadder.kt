package pianocoach.practice

/** One visit to a ladder step (R11.7): its tempo percent and the passes played there. */
data class LadderStep(
    val step: Int,
    val percent: Int,
    val passes: Int,
    val cleanPasses: Int,
)

/** A saved ladder session (R11.7). */
data class LadderRecord(
    val target: Int,
    val steps: List<LadderStep>,
    /** Tempo percent of the highest step with 2 consecutive clean passes, or null. */
    val reached: Int?,
    val complete: Boolean,
    /** The step, from 1, the next ladder session of the piece starts on. */
    val endStep: Int,
)

/** What a ladder session does after a pass (R11.3). */
enum class LadderMove(
    val wire: String,
) {
    STAY("stay"),
    UP("up"),
    DOWN("down"),
    COMPLETE("complete"),
}

/**
 * The tempo ladder (R11): five steps at 60–100 % of [target]; up after 2 consecutive clean passes,
 * down after 2 unclean ones above the first step, complete after 2 clean on the last; at most
 * [MAX_PASSES] passes. Starts on [startStep] with both counts at 0 (R11.5).
 */
class TempoLadder(
    val target: Int,
    startStep: Int = 1,
) {
    var step: Int = startStep.coerceIn(1, STEPS.size)
        private set
    var passes: Int = 0
        private set
    var finished: Boolean = false
        private set
    private var cleanRun = 0
    private var uncleanRun = 0
    private var reachedStep = 0
    private var complete = false
    private val visits = mutableListOf<LadderStep>()

    /** The current step's tempo percent. */
    val percent: Int get() = percent(target, step)

    /** Records a finished pass on the current step and moves (R11.3, R11.4). */
    fun pass(clean: Boolean): LadderMove {
        check(!finished) { "The ladder session has finished" }
        passes++
        val last = visits.lastOrNull()
        if (last?.step == step) {
            visits[visits.lastIndex] = last.copy(passes = last.passes + 1, cleanPasses = last.cleanPasses + if (clean) 1 else 0)
        } else {
            visits += LadderStep(step, percent, 1, if (clean) 1 else 0)
        }
        if (clean) {
            cleanRun++
            uncleanRun = 0
        } else {
            uncleanRun++
            cleanRun = 0
        }
        val move =
            when {
                cleanRun >= 2 && step == STEPS.size -> LadderMove.COMPLETE
                cleanRun >= 2 -> LadderMove.UP
                uncleanRun >= 2 && step > 1 -> LadderMove.DOWN
                else -> LadderMove.STAY
            }
        if (move == LadderMove.UP || move == LadderMove.COMPLETE) reachedStep = maxOf(reachedStep, step)
        when (move) {
            LadderMove.COMPLETE -> complete = true
            LadderMove.UP -> step++
            LadderMove.DOWN -> step--
            LadderMove.STAY -> {}
        }
        if (move != LadderMove.STAY) {
            cleanRun = 0
            uncleanRun = 0
        }
        if (complete || passes >= MAX_PASSES) finished = true
        return move
    }

    /** The record to save (R11.7), or null before the first finished pass. */
    fun record(): LadderRecord? =
        if (passes == 0) {
            null
        } else {
            LadderRecord(target, visits.toList(), reachedStep.takeIf { it > 0 }?.let { percent(target, it) }, complete, step)
        }

    companion object {
        /** Step tempos as percent of the target. */
        val STEPS = listOf(60, 70, 80, 90, 100)
        const val MAX_PASSES = 100

        /** Step [step]'s tempo percent of [target], rounded half up; may be below 50 (R11.1). */
        fun percent(
            target: Int,
            step: Int,
        ): Int = (target * STEPS[step - 1] + 50) / 100

        /** A pass is clean with no wrong note and no missed event (R11.2). */
        fun clean(
            wrongNotes: Int,
            missed: Int,
        ): Boolean = wrongNotes == 0 && missed == 0

        /** Where the next ladder session of [scoreId] starts (R11.5): the latest saved session's end step, else 1. */
        fun startStep(
            entries: List<HistoryEntry>,
            scoreId: String,
        ): Int =
            entries
                .filter { it.scoreId == scoreId && it.ladder != null }
                .maxByOrNull { it.finishedAtMs }
                ?.ladder
                ?.endStep
                ?: 1
    }
}
