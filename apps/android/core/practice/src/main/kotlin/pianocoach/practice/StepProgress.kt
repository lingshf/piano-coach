package pianocoach.practice

import pianocoach.score.ExpectedEvent

/** A session played as steps of their own, each a [PracticeSession] on [stepEvents] (R12 chunks, R13 hands in turn). */
interface StepProgress {
    val passLimit: Int
    val passes: Int
    val finished: Boolean
    val goalReached: Boolean

    /** Clean passes in a row the current step needs. */
    val needed: Int
    val stepEvents: List<ExpectedEvent>

    /** Records a finished pass of the current step and moves. */
    fun pass(clean: Boolean): ChunkMove

    /** The quiet progress text naming the step; the caller adds the pass. */
    fun text(): String?
}

/**
 * Moves through steps needing [needed] clean passes in a row each, never back (R12.4, R13.3); the
 * session ends at the last step's goal or after [passLimit] passes in all (R12.5, R13.4).
 */
class StepCounter(
    private val needed: List<Int>,
    private val passLimit: Int,
) {
    var index = 0
        private set
    var passes = 0
        private set
    var streak = 0
        private set
    var finished = false
        private set
    var goalReached = false
        private set

    fun pass(clean: Boolean): ChunkMove {
        check(!finished) { "The session has finished" }
        passes++
        streak = if (clean) streak + 1 else 0
        val last = index == needed.lastIndex
        val move =
            when {
                last && streak >= needed[index] -> ChunkMove.GOAL_REACHED
                passes >= passLimit -> ChunkMove.PASS_LIMIT_REACHED
                streak >= needed[index] -> ChunkMove.NEXT
                else -> ChunkMove.STAY
            }
        when (move) {
            ChunkMove.GOAL_REACHED -> {
                goalReached = true
                finished = true
            }
            ChunkMove.PASS_LIMIT_REACHED -> finished = true
            ChunkMove.NEXT -> {
                index++
                streak = 0
            }
            ChunkMove.STAY -> {}
        }
        return move
    }
}
