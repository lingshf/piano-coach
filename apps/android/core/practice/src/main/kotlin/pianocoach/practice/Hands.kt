package pianocoach.practice

import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection

/** One stage of a hands-in-turn session (R13.1): [hands]' events [firstEvent]..[lastEvent] in that hand's list. */
data class HandStage(
    val stage: Int,
    val hands: HandSelection,
    val firstEvent: Int,
    val lastEvent: Int,
    val events: List<ExpectedEvent>,
    val needed: Int,
)

/** A section's stages: right hand, left hand, then both; both alone when either hand has nothing in it (R13.1). */
data class HandsPlan(
    val stages: List<HandStage>,
) {
    companion object {
        /** The plan for a score's events per hand, its [section] (selected with both hands) and [goal]. */
        fun of(
            events: (HandSelection) -> List<ExpectedEvent>,
            section: Section?,
            goal: Int,
        ): HandsPlan {
            require(goal >= 1) { "goal must be at least 1" }
            val all = events(HandSelection.BOTH)
            val both = section?.select(all) ?: all
            require(both.isNotEmpty()) { "section has no expected events" }
            val firstBoth = all.indexOfFirst { it === both.first() }.coerceAtLeast(0)
            val bothStage = HandStage(0, HandSelection.BOTH, firstBoth, firstBoth + both.size - 1, both, goal)
            val from = both.first().quarter
            val to = both.last().quarter
            val hands =
                listOf(HandSelection.RIGHT, HandSelection.LEFT).map { h ->
                    val list = events(h)
                    val idx = list.indices.filter { list[it].quarter in from..to }
                    if (idx.isEmpty()) null else HandStage(0, h, idx.first(), idx.last(), idx.map { list[it] }, minOf(2, goal))
                }
            val stages = if (hands.any { it == null }) listOf(bothStage) else hands.filterNotNull() + bothStage
            return HandsPlan(stages.mapIndexed { i, s -> s.copy(stage = i + 1) })
        }
    }
}

/** One stage reached in a hands-in-turn session as saved (R13.7). */
data class HandsVisit(
    val stage: Int,
    val hands: HandSelection,
    val passes: Int,
    val cleanPasses: Int,
)

/** A saved hands-in-turn session (R13.7). */
data class HandsRecord(
    val stages: List<HandsVisit>,
    val completed: Boolean,
)

/** A hands-in-turn session's progress (R13.3, R13.4); each pass is graded by a [PracticeSession] on the stage. */
class HandsSession(
    val plan: HandsPlan,
    override val passLimit: Int = PracticeSession.PASS_LIMIT,
) : StepProgress {
    private val steps = StepCounter(plan.stages.map { it.needed }, passLimit)
    private val visits = mutableListOf(visit(0))

    val stage: HandStage get() = plan.stages[steps.index]
    override val passes get() = steps.passes
    override val finished get() = steps.finished
    override val goalReached get() = steps.goalReached
    override val needed get() = stage.needed
    override val stepEvents get() = stage.events

    override fun pass(clean: Boolean): ChunkMove {
        val v = visits.last()
        visits[visits.lastIndex] = v.copy(passes = v.passes + 1, cleanPasses = v.cleanPasses + if (clean) 1 else 0)
        val move = steps.pass(clean)
        if (move == ChunkMove.NEXT) visits += visit(steps.index)
        return move
    }

    /** The record to save (R13.7): every stage reached so far. */
    fun record() = HandsRecord(visits.toList(), goalReached)

    /** "Right hand · 1 of 3" (R13.6); null when the session is plain practice with both hands. */
    override fun text(): String? {
        if (plan.stages.size == 1) return null
        val name =
            when (stage.hands) {
                HandSelection.RIGHT -> "Right hand"
                HandSelection.LEFT -> "Left hand"
                HandSelection.BOTH -> "Both hands"
            }
        return "$name · ${stage.stage} of ${plan.stages.size}"
    }

    private fun visit(i: Int) = plan.stages[i].let { HandsVisit(it.stage, it.hands, 0, 0) }
}
