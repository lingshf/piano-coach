package pianocoach.practice

import pianocoach.score.ExpectedEvent

/** Result of grading one played note (R3, R4). */
enum class NoteResult(val wire: String) {
    IGNORED("ignored"),
    WRONG("wrong"),
    MATCH("match"),
    EVENT_COMPLETED("eventCompleted"),
    PASS_COMPLETED("passCompleted"),
    GOAL_REACHED("goalReached"),
    PASS_LIMIT_REACHED("passLimitReached"),
}

/**
 * Measures [from]..[to] inclusive (R4.1). In a score with repeats or jumps it runs in performance
 * order from the [fromOccurrence]-th time measure [from] is played to the end of the first run of
 * measure [to] after it (R8.10).
 */
data class Section(val from: Int, val to: Int, val fromOccurrence: Int = 1) {
    /** This section's events out of a score's [all] events (in performance order). */
    fun select(all: List<ExpectedEvent>): List<ExpectedEvent> {
        if (all.all { it.occurrence == 1 } && fromOccurrence == 1) return all.filter { it.measure in from..to }
        val start = all.indexOfFirst { it.measure == from && it.occurrence == fromOccurrence }
        if (start < 0) return emptyList()
        val firstTo = (start until all.size).firstOrNull { all[it].measure == to } ?: return emptyList()
        var end = firstTo
        while (end + 1 < all.size && all[end + 1].measure == to) end++
        return all.subList(start, end + 1).toList()
    }
}

/** Within this many semitones of an ornament's main note, a played note is ornamentation (R8.8). */
const val ORNAMENT_RANGE = 2

internal fun nearOrnament(
    pitch: Int,
    ornaments: Collection<Int>,
) = ornaments.any { kotlin.math.abs(pitch - it) <= ORNAMENT_RANGE }

data class WrongNote(
    val pass: Int,
    val event: Int,
    val measure: Int,
    val beat: Double,
    val expected: List<Int>,
    val played: Int,
)

data class PassSummary(val wrongNotes: Int, val clean: Boolean)

data class MeasureErrors(val measure: Int, val errors: Int)

data class PracticeReport(
    val totalEvents: Int,
    val completedEvents: Int,
    val firstTryEvents: Int,
    val accuracy: Double,
    val wrongNoteCount: Int,
    val elapsedMs: Long,
    val streak: Int,
    val goalReached: Boolean,
    val finished: Boolean,
    val passes: List<PassSummary>,
    val wrongNotes: List<WrongNote>,
    val measureErrors: List<MeasureErrors>,
)

/**
 * Wait-mode practice of one section: the single judge of right and wrong (D1–D4, R3–R5).
 *
 * Pure Kotlin and not thread-safe; callers serialise access (the app does it on one dispatcher).
 * Times are milliseconds on any monotonic clock.
 */
class PracticeSession(
    allEvents: List<ExpectedEvent>,
    val section: Section? = null,
    val goal: Int = DEFAULT_GOAL,
    val passLimit: Int = PASS_LIMIT,
) {
    val events: List<ExpectedEvent> =
        section?.select(allEvents) ?: allEvents

    init {
        require(events.isNotEmpty()) { "section has no expected events" }
        require(goal >= 1) { "goal must be at least 1" }
    }

    var cursor = 0
        private set
    var paused = false
        private set
    var finished = false
        private set
    var goalReached = false
        private set
    var streak = 0
        private set

    /** Pitches of the current event already matched in this attempt. */
    val matchedPitches: Set<Int> get() = matched

    val currentEvent: ExpectedEvent get() = events[cursor]

    /** 1-based number of the pass in progress (or the last pass once finished). */
    val passNumber: Int get() = passes.size + if (finished) 0 else 1

    private val matched = HashSet<Int>()

    /** Ornament pitches of the last completed event that had some, still active (R8.8). */
    private val carry = HashSet<Int>()
    private var wrongInEvent = 0
    private var wrongInPass = 0
    private var completedEvents = 0
    private var firstTryEvents = 0
    private var wrongNoteCount = 0
    private val passes = ArrayList<PassSummary>()
    private val wrongNotes = ArrayList<WrongNote>()
    private val errorsByMeasure = sortedMapOf<Int, Int>()

    private var clockStarted = false
    private var runningSince: Long? = null
    private var elapsedMs = 0L

    /** Grades one played note (note-on with velocity > 0) at [timeMs] (R3). */
    fun play(pitch: Int, timeMs: Long): NoteResult {
        if (finished || paused) return NoteResult.IGNORED
        val event = events[cursor]
        val required = pitch in event.pitches
        if (if (required) pitch in matched else pitch in event.graces || nearOrnament(pitch, event.ornaments + carry)) {
            return NoteResult.IGNORED
        }
        if (!clockStarted) {
            clockStarted = true
            runningSince = timeMs
        }
        if (!required) {
            recordWrong(event, pitch)
            return NoteResult.WRONG
        }
        matched += pitch
        if (!nearOrnament(pitch, carry)) carry.clear()
        if (matched.size < event.pitches.size) return NoteResult.MATCH

        completedEvents++
        if (wrongInEvent == 0) firstTryEvents++
        matched.clear()
        wrongInEvent = 0
        if (event.ornaments.isNotEmpty()) {
            carry.clear()
            carry += event.ornaments
        }
        if (cursor < events.lastIndex) {
            cursor++
            return NoteResult.EVENT_COMPLETED
        }
        return endPass(timeMs)
    }

    fun pause(timeMs: Long) {
        if (paused || finished) return
        paused = true
        stopClock(timeMs)
    }

    fun resume(timeMs: Long) {
        if (!paused) return
        paused = false
        if (clockStarted && !finished) runningSince = timeMs
    }

    /** Clears all progress; keeps events, section and goal (R5). */
    fun restart() {
        cursor = 0
        paused = false
        finished = false
        goalReached = false
        streak = 0
        matched.clear()
        carry.clear()
        wrongInEvent = 0
        wrongInPass = 0
        completedEvents = 0
        firstTryEvents = 0
        wrongNoteCount = 0
        passes.clear()
        wrongNotes.clear()
        errorsByMeasure.clear()
        clockStarted = false
        runningSince = null
        elapsedMs = 0
    }

    fun report(timeMs: Long): PracticeReport {
        val running = runningSince?.let { timeMs - it } ?: 0L
        return PracticeReport(
            totalEvents = events.size,
            completedEvents = completedEvents,
            firstTryEvents = firstTryEvents,
            accuracy = if (completedEvents == 0) 1.0 else firstTryEvents.toDouble() / completedEvents,
            wrongNoteCount = wrongNoteCount,
            elapsedMs = elapsedMs + running,
            streak = streak,
            goalReached = goalReached,
            finished = finished,
            passes = passes.toList(),
            wrongNotes = wrongNotes.toList(),
            measureErrors = errorsByMeasure.map { MeasureErrors(it.key, it.value) },
        )
    }

    private fun recordWrong(event: ExpectedEvent, pitch: Int) {
        wrongInEvent++
        wrongInPass++
        wrongNoteCount++
        errorsByMeasure.merge(event.measure, 1, Int::plus)
        if (wrongNotes.size < MAX_WRONG_RECORDS) {
            wrongNotes += WrongNote(passes.size + 1, cursor, event.measure, event.beat, event.pitches, pitch)
        }
    }

    private fun endPass(timeMs: Long): NoteResult {
        val clean = wrongInPass == 0
        passes += PassSummary(wrongInPass, clean)
        wrongInPass = 0
        streak = if (clean) streak + 1 else 0
        cursor = 0
        carry.clear()
        return when {
            streak >= goal -> {
                goalReached = true
                finish(timeMs)
                NoteResult.GOAL_REACHED
            }
            passes.size >= passLimit -> {
                finish(timeMs)
                NoteResult.PASS_LIMIT_REACHED
            }
            else -> NoteResult.PASS_COMPLETED
        }
    }

    private fun finish(timeMs: Long) {
        finished = true
        stopClock(timeMs)
    }

    private fun stopClock(timeMs: Long) {
        runningSince?.let { elapsedMs += timeMs - it }
        runningSince = null
    }

    companion object {
        const val DEFAULT_GOAL = 3
        const val PASS_LIMIT = 100
        const val MAX_WRONG_RECORDS = 1000
    }
}
