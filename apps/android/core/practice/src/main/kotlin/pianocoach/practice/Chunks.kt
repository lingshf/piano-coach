package pianocoach.practice

import pianocoach.score.ExpectedEvent

/** A run of a section's events (indices within the section, inclusive) and its written measures (R12.2, R12.7). */
data class EventRange(
    val firstEvent: Int,
    val lastEvent: Int,
    val from: Int,
    val to: Int,
)

/** One step of a chunked session (R12.3): chunks [firstChunk]..[lastChunk], from 1, needing [needed] clean passes. */
data class ChunkStep(
    val step: Int,
    val firstChunk: Int,
    val lastChunk: Int,
    val range: EventRange,
    val needed: Int,
)

/** A section split into chunks and steps (R12.1–R12.4). */
data class ChunkPlan(
    val playedMeasures: Int,
    val chunks: List<EventRange>,
    val steps: List<ChunkStep>,
) {
    companion object {
        /** The plan for a section's [events] in performance order with [goal] (R12.1–R12.4). */
        fun of(
            events: List<ExpectedEvent>,
            goal: Int,
        ): ChunkPlan {
            require(events.isNotEmpty()) { "section has no expected events" }
            require(goal >= 1) { "goal must be at least 1" }
            val starts =
                events.indices.filter { i ->
                    i == 0 || events[i].measure != events[i - 1].measure || events[i].occurrence != events[i - 1].occurrence
                }

            fun range(
                first: Int,
                last: Int,
            ) = EventRange(first, last, events[first].measure, events[last].measure)

            val bounds =
                if (starts.size <= 3) {
                    listOf(0)
                } else {
                    (starts.indices step 2).map { starts[it] }.let { if (starts.size % 2 == 1) it.dropLast(1) else it }
                }
            val chunks = bounds.mapIndexed { k, first -> range(first, (bounds.getOrNull(k + 1) ?: events.size) - 1) }
            val steps = mutableListOf<ChunkStep>()

            fun add(
                firstChunk: Int,
                lastChunk: Int,
            ) {
                steps +=
                    ChunkStep(
                        steps.size + 1,
                        firstChunk,
                        lastChunk,
                        range(chunks[firstChunk - 1].firstEvent, chunks[lastChunk - 1].lastEvent),
                        minOf(2, goal),
                    )
            }
            add(1, 1)
            for (k in 2..chunks.size) {
                add(k, k)
                add(1, k)
            }
            steps[steps.lastIndex] = steps.last().copy(needed = goal)
            return ChunkPlan(starts.size, chunks, steps)
        }
    }
}

/** One step reached in a chunked session as saved (R12.8). */
data class ChunkVisit(
    val step: Int,
    val from: Int,
    val to: Int,
    val passes: Int,
    val cleanPasses: Int,
)

/** A saved chunked session (R12.8). */
data class ChunksRecord(
    val steps: List<ChunkVisit>,
    val completed: Boolean,
)

/** What a chunked session does after a pass (R12.4, R12.5). */
enum class ChunkMove(
    val wire: String,
) {
    STAY("stay"),
    NEXT("next"),
    GOAL_REACHED("goalReached"),
    PASS_LIMIT_REACHED("passLimitReached"),
}

/**
 * A chunked session's progress (R12.4, R12.5): which step is played and when to move on. The
 * grading of each pass stays with [PracticeSession]; this only counts clean passes.
 */
class ChunkSession(
    val plan: ChunkPlan,
    val passLimit: Int = PracticeSession.PASS_LIMIT,
) {
    /** Index into [ChunkPlan.steps] of the step being played. */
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
    private val visits = mutableListOf(visit(0))

    val step: ChunkStep get() = plan.steps[index]
    val last: Boolean get() = index == plan.steps.lastIndex

    /** Records a finished pass of the current step and moves (R12.4, R12.5). */
    fun pass(clean: Boolean): ChunkMove {
        check(!finished) { "The chunked session has finished" }
        passes++
        val v = visits.last()
        visits[visits.lastIndex] = v.copy(passes = v.passes + 1, cleanPasses = v.cleanPasses + if (clean) 1 else 0)
        streak = if (clean) streak + 1 else 0
        val move =
            when {
                last && streak >= step.needed -> ChunkMove.GOAL_REACHED
                passes >= passLimit -> ChunkMove.PASS_LIMIT_REACHED
                streak >= step.needed -> ChunkMove.NEXT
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
                visits += visit(index)
            }
            ChunkMove.STAY -> {}
        }
        return move
    }

    /** The record to save (R12.8): every step reached so far. */
    fun record() = ChunksRecord(visits.toList(), goalReached)

    /** "Chunk 3 of 7 · m. 1–4" (R12.7); the caller adds the pass. */
    fun text(): String {
        val r = step.range
        val m = if (r.from == r.to) "m. ${r.from}" else "m. ${r.from}–${r.to}"
        return "Chunk ${step.step} of ${plan.steps.size} · $m"
    }

    private fun visit(i: Int) = plan.steps[i].let { ChunkVisit(it.step, it.range.from, it.range.to, 0, 0) }
}

/**
 * A chunked session's report (R12.8) from the [steps]' reports in order: [totalEvents] is the
 * section's; counts, passes, wrong notes and measure errors are summed over every pass.
 */
fun chunkedReport(
    totalEvents: Int,
    steps: List<PracticeReport>,
    goalReached: Boolean,
    finished: Boolean,
): PracticeReport {
    val completed = steps.sumOf { it.completedEvents }
    val firstTry = steps.sumOf { it.firstTryEvents }
    var before = 0
    val wrong = mutableListOf<WrongNote>()
    for (r in steps) {
        r.wrongNotes.forEach { if (wrong.size < PracticeSession.MAX_WRONG_RECORDS) wrong += it.copy(pass = it.pass + before) }
        before += r.passes.size
    }
    val errors = sortedMapOf<Int, Int>()
    steps.forEach { r -> r.measureErrors.forEach { errors.merge(it.measure, it.errors, Int::plus) } }
    return PracticeReport(
        totalEvents = totalEvents,
        completedEvents = completed,
        firstTryEvents = firstTry,
        accuracy = if (completed == 0) 1.0 else firstTry.toDouble() / completed,
        wrongNoteCount = steps.sumOf { it.wrongNoteCount },
        elapsedMs = steps.sumOf { it.elapsedMs },
        streak = steps.lastOrNull()?.streak ?: 0,
        goalReached = goalReached,
        finished = finished,
        passes = steps.flatMap { it.passes },
        wrongNotes = wrong,
        measureErrors = errors.map { MeasureErrors(it.key, it.value) },
    )
}
