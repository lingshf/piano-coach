package io.github.lingshf.pianocoach.practice

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import pianocoach.input.KeyEvent
import pianocoach.practice.GradeRecord
import pianocoach.practice.Section
import pianocoach.practice.TempoReport
import pianocoach.practice.TempoResult
import pianocoach.practice.TempoSession
import pianocoach.score.ExpectedEvent

/** What the UI shows about a tempo-mode run (AN11); derived only from [TempoSession]. */
data class TempoView(
    val totalEvents: Int,
    val bpm: Double,
    val tempoPercent: Int,
    val countInBeats: Int,
    val beatMs: Double,
    val started: Boolean,
    val paused: Boolean,
    val finished: Boolean,
    /** Song time when the view was published. */
    val songMs: Double,
    /** The first event not graded yet and the pitches of it already played; null once all are graded. */
    val next: Int?,
    val nextEvent: ExpectedEvent?,
    /** Song time [nextEvent] is due at (R6.2). */
    val nextDueMs: Double?,
    val matchedPitches: Set<Int>,
    val lastGrade: GradeRecord?,
    val lastResult: TempoResult? = null,
    val lastPlayed: Int? = null,
    val feedbackSeq: Long = 0,
) {
    /** Still in the count-in: song time before the first click after it. */
    val countingIn: Boolean get() = started && songMs < countInBeats * beatMs
}

/**
 * Feeds played notes into the one [TempoSession] (D1, D7). Thread-safe; times are milliseconds on
 * [clockMs]. Call [tick] as time passes so missed events show up without a key press.
 */
class TempoController(private val clockMs: () -> Long = { System.nanoTime() / 1_000_000 }) {
    private var session: TempoSession? = null
    private var seq = 0L
    private val _view = MutableStateFlow<TempoView?>(null)
    val view: StateFlow<TempoView?> = _view.asStateFlow()

    /** Prepares a run that has not started; [begin] starts the count-in. */
    @Synchronized
    fun prepare(
        events: List<ExpectedEvent>,
        section: Section?,
        markedBpm: Double,
        tempoPercent: Int,
    ): TempoSession {
        seq = 0
        return TempoSession(events, section, markedBpm, tempoPercent).also {
            session = it
            publish(null, null)
        }
    }

    @Synchronized
    fun stop() {
        session = null
        _view.value = null
    }

    @Synchronized
    fun begin() {
        session?.start(clockMs())
        publish()
    }

    @Synchronized
    fun onKey(key: KeyEvent): TempoResult? {
        val s = session ?: return null
        if (key !is KeyEvent.Played) return null
        val result = s.play(key.pitch, key.timeMs.takeIf { it > 0 } ?: clockMs())
        if (result != TempoResult.IGNORED) seq++
        publish(result, key.pitch)
        return result
    }

    @Synchronized
    fun pause() {
        session?.pause(clockMs())
        publish()
    }

    @Synchronized
    fun resume() {
        session?.resume(clockMs())
        publish()
    }

    /** Song time now, or null when nothing is running. */
    @Synchronized
    fun songTime(): Double? = session?.takeIf { it.started }?.songTime(clockMs())

    /**
     * Closes expired windows (missed events) and republishes. The clock lags by [DELIVERY_MS] so a
     * key stamped inside its window but delivered a moment later is still graded by its own time.
     */
    @Synchronized
    fun tick() {
        val s = session ?: return
        val before = s.nextEvent()
        s.advance(clockMs() - DELIVERY_MS)
        // An event the clock just graded missed is newer than the last played result.
        if (s.nextEvent() != before) publish(null, null) else publish()
    }

    @Synchronized
    fun report(): TempoReport? = session?.report(clockMs())

    companion object {
        const val DELIVERY_MS = 50L
    }

    private fun publish(
        result: TempoResult? = _view.value?.lastResult,
        played: Int? = _view.value?.lastPlayed,
    ) {
        val s = session ?: return
        val next = s.nextEvent()
        val last = (s.events.indices).mapNotNull { s.grade(it) }.maxByOrNull { it.event }
        _view.value =
            TempoView(
                totalEvents = s.events.size,
                bpm = s.bpm,
                tempoPercent = s.tempoPercent,
                countInBeats = s.countInBeats,
                beatMs = s.beatMs,
                started = s.started,
                paused = s.paused,
                finished = s.finished,
                songMs = s.songTime(clockMs()),
                next = next,
                nextEvent = next?.let { s.events[it] },
                nextDueMs = next?.let { s.due[it] },
                matchedPitches = next?.let { s.matched(it) }.orEmpty(),
                lastGrade = last,
                lastResult = result,
                lastPlayed = played,
                feedbackSeq = seq,
            )
    }
}
