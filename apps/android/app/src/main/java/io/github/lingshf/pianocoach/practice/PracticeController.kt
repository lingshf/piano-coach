package io.github.lingshf.pianocoach.practice

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import pianocoach.input.KeyEvent
import pianocoach.practice.NoteResult
import pianocoach.practice.PracticeReport
import pianocoach.practice.PracticeSession
import pianocoach.practice.Section
import pianocoach.score.ExpectedEvent

/** What the UI shows about the running practice; derived only from [PracticeSession]. */
data class PracticeView(
    val totalEvents: Int,
    val cursor: Int,
    val current: ExpectedEvent,
    val matchedPitches: Set<Int>,
    val passNumber: Int,
    val streak: Int,
    val goal: Int,
    val paused: Boolean,
    val finished: Boolean,
    val goalReached: Boolean,
    val lastResult: NoteResult? = null,
    val lastPlayed: Int? = null,
    /** Increments on every graded note so the UI can flash feedback even for repeated results. */
    val feedbackSeq: Long = 0,
)

/**
 * Feeds played notes from every input source (MIDI or on-screen keyboard) into the one
 * [PracticeSession] (D1). Thread-safe; times are milliseconds on [clockMs].
 */
class PracticeController(private val clockMs: () -> Long = { System.nanoTime() / 1_000_000 }) {
    private var session: PracticeSession? = null
    private var seq = 0L
    private val _view = MutableStateFlow<PracticeView?>(null)
    val view: StateFlow<PracticeView?> = _view.asStateFlow()

    @Synchronized
    fun start(events: List<ExpectedEvent>, section: Section?, goal: Int) {
        session = PracticeSession(events, section, goal)
        publish(null, null)
    }

    @Synchronized
    fun stop() {
        session = null
        _view.value = null
    }

    /** Grades [Played] keys; releases are never graded (R2). */
    @Synchronized
    fun onKey(key: KeyEvent): NoteResult? {
        val s = session ?: return null
        if (key !is KeyEvent.Played) return null
        val result = s.play(key.pitch, key.timeMs.takeIf { it > 0 } ?: clockMs())
        publish(result, key.pitch, graded = true)
        return result
    }

    @Synchronized fun pause() {
        session?.pause(clockMs())
        publish()
    }

    @Synchronized fun resume() {
        session?.resume(clockMs())
        publish()
    }

    @Synchronized fun restart() {
        session?.restart()
        publish(null, null)
    }

    @Synchronized fun report(): PracticeReport? = session?.report(clockMs())

    private fun publish(
        result: NoteResult? = _view.value?.lastResult,
        played: Int? = _view.value?.lastPlayed,
        graded: Boolean = false,
    ) {
        val s = session ?: return
        if (graded) seq++
        _view.value =
            PracticeView(
                totalEvents = s.events.size,
                cursor = s.cursor,
                current = s.currentEvent,
                matchedPitches = s.matchedPitches.toSet(),
                passNumber = s.passNumber,
                streak = s.streak,
                goal = s.goal,
                paused = s.paused,
                finished = s.finished,
                goalReached = s.goalReached,
                lastResult = result,
                lastPlayed = played,
                feedbackSeq = seq,
            )
    }
}
