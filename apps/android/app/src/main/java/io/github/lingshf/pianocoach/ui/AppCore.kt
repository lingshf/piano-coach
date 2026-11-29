package io.github.lingshf.pianocoach.ui

import io.github.lingshf.pianocoach.history.HistoryStore
import io.github.lingshf.pianocoach.history.MemoryHistoryStore
import io.github.lingshf.pianocoach.history.UnreadableHistoryException
import io.github.lingshf.pianocoach.playback.DemoPlayer
import io.github.lingshf.pianocoach.playback.DemoSchedule
import io.github.lingshf.pianocoach.playback.DemoStep
import io.github.lingshf.pianocoach.playback.PianoOutput
import io.github.lingshf.pianocoach.playback.Synth
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.practice.TempoController
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreBackend
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.score.ScorePage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import pianocoach.input.KeyEvent
import pianocoach.practice.HistoryEntry
import pianocoach.practice.PracticeHistory
import pianocoach.practice.PracticeReport
import pianocoach.practice.PracticeSession
import pianocoach.practice.Section
import pianocoach.practice.TempoReport
import pianocoach.practice.TempoSession
import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection
import pianocoach.score.PerformanceScore
import java.io.InputStream
import java.util.UUID
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

/** Wait mode waits for each note (D1–D4); tempo mode plays the section once against the clock (D7). */
enum class PracticeMode { WAIT, TEMPO }

data class AppUiState(
    val scores: List<ScoreInfo> = emptyList(),
    val selected: ScoreInfo? = null,
    val loading: Boolean = true,
    val error: String? = null,
    val audioError: String? = null,
    val importing: Boolean = false,
    val importError: String? = null,
    val pages: List<ScorePage> = emptyList(),
    /** Counts published engravings: the view redraws (and re-reports) every page of a new one, even one equal to the last. */
    val engraving: Int = 0,
    val pitches: Map<String, Int> = emptyMap(),
    val measures: IntRange? = null,
    /** How often each repeated measure is played (R8.10); empty when the score plays straight through. */
    val repeats: Map<Int, Int> = emptyMap(),
    /** The score has repeats or jumps, so a section may end in a measure numbered before its start (R8.10). */
    val performanceOrder: Boolean = false,
    val hands: HandSelection = HandSelection.BOTH,
    val section: Section? = null,
    val goal: Int = PracticeSession.DEFAULT_GOAL,
    /** The measure the screen follows (AN15): the current notes', or the demo's while it plays. */
    val followMeasure: String? = null,
    /** The score view keeps [followMeasure] and the next system in view; scrolling by hand pauses it. */
    val following: Boolean = true,
    val demoPlaying: Boolean = false,
    /** The demo plays on the connected piano rather than on this device (AN14). */
    val demoOnPiano: Boolean = false,
    /** The connected piano cannot play the demo, or it stopped taking the demo (AN14). */
    val pianoError: String? = null,
    /**
     * Notes the app started on a piano may still sound there: their release did not get through
     * (AN14). It outlives that connection and clears once all notes off reaches that piano again.
     */
    val pianoStuckNotes: String? = null,
    val demoTempo: Double = 1.0,
    val demoHighlight: Set<String> = emptySet(),
    val report: PracticeReport? = null,
    val historyError: String? = null,
    val mode: PracticeMode = PracticeMode.WAIT,
    /** Tempo mode: percent of the marked tempo (R6.1) and whether the metronome keeps clicking after the count-in. */
    val tempoPercent: Int = 100,
    val metronome: Boolean = true,
    val tempoReport: TempoReport? = null,
)

/**
 * Orchestrates Score, Input, Practice and Playback for the screen; no practice rule lives here.
 * All calls and all [scope] coroutines run on one thread (Main in the app).
 *
 * - Results of a load or render apply only while their score selection (and viewport) is current.
 * - While the demo plays, no key is graded, and every action that rebuilds practice stops the demo
 *   first (demo playback is never a pass).
 * - The demo plays on the connected piano over MIDI with no local sound, or on this device when no
 *   piano that accepts MIDI is open ([pianoOut], AN14). If that piano goes away mid-demo, its notes
 *   are released (all notes off) and the demo carries on locally. Stopping the demo, going to the
 *   background or closing releases every note (CC123). A piano whose MIDI in could not be opened,
 *   or that stopped taking messages, never shows a demo as playing: the demo is refused or
 *   stopped and [AppUiState.pianoError] says why (it is not moved to this device unasked).
 */
class AppCore(
    private val scope: CoroutineScope,
    private val backend: ScoreBackend,
    private val synth: Synth,
    keys: Flow<KeyEvent>,
    val practice: PracticeController = PracticeController(),
    private val clockMs: () -> Long = { System.nanoTime() / 1_000_000 },
    private val historyStore: HistoryStore = MemoryHistoryStore(),
    private val wallClockMs: () -> Long = System::currentTimeMillis,
    val tempo: TempoController = TempoController(clockMs),
    private val pianoOut: StateFlow<PianoOutput> = MutableStateFlow(PianoOutput.None),
    /**
     * Where the demo keeps time. The app uses a background dispatcher so a slow frame cannot hold
     * notes back; the run still belongs to [scope], and what it shows is applied there.
     */
    private val demoContext: CoroutineContext = EmptyCoroutineContext,
) {
    companion object {
        private const val RECONNECT_HINT = "Reconnect the piano, or disconnect it to hear the demo on this device."

        /** How often a tempo run checks the clock for clicks and missed notes. */
        const val TEMPO_TICK_MS = 10L

        /** Metronome clicks: high, short notes on the synth (accented first beat). */
        const val CLICK_ACCENT = 96
        const val CLICK = 89

        /** The score a history entry belongs to: bundled and imported files never share an id. */
        fun historyId(info: ScoreInfo) = (if (info.imported) "imported:" else "bundled:") + info.asset
    }

    /** Where the demo plays now: the piano it started on, or [synth]. */
    private var demoOut: Synth = synth

    /** The piano the demo plays on, or null when it plays on this device. */
    private var demoPiano: PianoOutput.Ready? = null

    /**
     * Pianos that may still sound notes, each with its line of [AppUiState.pianoStuckNotes], by
     * device identity, or by the connection itself for a piano without one (it cannot be
     * recognised when opened again, so it is never assumed silenced by another connection).
     */
    private val stuckOwners = LinkedHashMap<Any, String>()

    /**
     * Guards [demoOut] between the demo's timing thread ([demoContext]) and this scope, which
     * switches and releases it. Only the run numbered [demoLiveRun] reaches [demoOut]: once a run
     * is released or ended none of its notes (nor its final release) go out, so a stopped run
     * finishing late cannot touch the next run's notes, and no note lands on a released piano.
     */
    private val demoLock = Any()
    private var demoLiveRun = 0

    private fun demoPlayer(run: Int) =
        DemoPlayer(
            object : Synth {
                override fun start() = null

                override fun stop() = Unit

                override fun noteOn(
                    pitch: Int,
                    velocity: Int,
                ) = synchronized(demoLock) { if (demoLiveRun == run) demoOut.noteOn(pitch, velocity) }

                override fun noteOff(pitch: Int) = synchronized(demoLock) { if (demoLiveRun == run) demoOut.noteOff(pitch) }

                override fun allNotesOff() = synchronized(demoLock) { if (demoLiveRun == run) demoOut.allNotesOff() }
            },
        )

    private val _ui = MutableStateFlow(AppUiState())
    val ui: StateFlow<AppUiState> = _ui.asStateFlow()

    private var loaded: LoadedScore? = null

    /** The score practice and the demo use now, for tests. */
    internal val loadedScore: LoadedScore? get() = loaded
    private var selection = 0
    private var viewport: Triple<Int, Int, Int>? = null
    private var loadJob: Job? = null
    private var renderJob: Job? = null
    private var demoJob: Job? = null
    private var tempoJob: Job? = null
    private var demoToken = 0
    private var demoWasPaused = false
    private var imports = 0

    private val _history = MutableStateFlow<List<HistoryEntry>>(emptyList())

    /** Every saved session (AN10), newest first. */
    val history: StateFlow<List<HistoryEntry>> = _history.asStateFlow()
    private val historyLoaded = CompletableDeferred<Boolean>()
    private val historyWrites = Mutex()

    // Removals made before the saved history is read; applied when it is merged in.
    private val removedScores = mutableSetOf<String>()
    private val removedEntries = mutableSetOf<String>()

    init {
        _ui.update { it.copy(audioError = synth.start()) }
        scope.launch {
            var previous: PianoOutput.Ready? = null
            pianoOut.collectLatest { out ->
                val ready = out as? PianoOutput.Ready
                val old = previous
                previous = ready
                if (_ui.value.demoPlaying && demoPiano != null && demoPiano !== ready) demoToDevice()
                // The connection released its notes before it was retired: keep that outcome.
                if (old != null && old !== ready) checkRelease(old)
                _ui.update { it.copy(pianoError = (out as? PianoOutput.Unavailable)?.let { u -> cannotPlay(u.reason) }) }
                if (ready?.identity != null && ready.identity in stuckOwners) {
                    // The piano is back: silence what may still be sounding on it.
                    ready.notes.allNotesOff()
                    checkRelease(ready)
                }
                ready
                    ?.notes
                    ?.failure
                    ?.filterNotNull()
                    ?.collect { reason -> pianoFailed(ready, reason) }
            }
        }
        scope.launch {
            // Sessions finished before the file is read are merged in, and nothing is written
            // until it has been read (or set aside), so an old history is never overwritten.
            var dropped = false
            val writable =
                try {
                    val read = historyStore.load()
                    val saved = read.filter { it.scoreId !in removedScores && it.id !in removedEntries }
                    dropped = saved.size != read.size
                    _history.update { now -> now.fold(saved) { all, e -> PracticeHistory.add(all, e) } }
                    true
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    _ui.update { it.copy(historyError = e.message ?: "The practice history could not be read") }
                    e is UnreadableHistoryException && e.setAside
                }
            historyLoaded.complete(writable)
            if (writable && (dropped || _history.value.isNotEmpty())) saveHistory()
        }
        scope.launch { keys.collect(::onKey) }
        scope.launch {
            practice.view
                .map { it?.current }
                .distinctUntilChanged()
                .collect { if (_ui.value.mode == PracticeMode.WAIT) follow(it) }
        }
        scope.launch {
            tempo.view
                .map { it?.nextEvent }
                .distinctUntilChanged()
                .collect { if (_ui.value.mode == PracticeMode.TEMPO) follow(it) }
        }
        // Observed on its own: the last note of a one-event section changes neither cursor nor pass.
        scope.launch {
            practice.view.map { it?.finished == true }.distinctUntilChanged().collect { finished ->
                if (!finished) return@collect
                val report = practice.report()
                _ui.update { it.copy(report = report) }
                report?.let(::record)
            }
        }
        scope.launch {
            // Opens the report once when a run finishes; an open report follows late regrades.
            var opened = false
            tempo.view.collect { v ->
                if (v?.finished != true) {
                    opened = false
                } else if (!opened) {
                    opened = true
                    _ui.update { it.copy(tempoReport = tempo.report()) }
                } else if (_ui.value.tempoReport != null) {
                    val r = tempo.report()
                    _ui.update { if (it.tempoReport != null) it.copy(tempoReport = r) else it }
                }
            }
        }
        scope.launch {
            try {
                val list = backend.listScores()
                _ui.update { it.copy(scores = list) }
                list.firstOrNull()?.let(::selectScore) ?: _ui.update { it.copy(loading = false, error = "No scores bundled") }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(loading = false, error = e.message ?: "Could not list the scores") }
            }
        }
    }

    fun selectScore(info: ScoreInfo) {
        stopDemo()
        loadJob?.cancel()
        renderJob?.cancel()
        val sel = ++selection
        loaded = null
        practice.stop()
        stopTempo()
        _ui.update {
            it.copy(
                selected = info,
                loading = true,
                error = null,
                pages = emptyList(),
                pitches = emptyMap(),
                measures = null,
                repeats = emptyMap(),
                performanceOrder = false,
                section = null,
                followMeasure = null,
                following = true,
                report = null,
                tempoReport = null,
            )
        }
        loadJob =
            scope.launch {
                val score =
                    try {
                        backend.load(info)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        if (sel == selection) _ui.update { it.copy(loading = false, error = e.message ?: "Could not load the score") }
                        return@launch
                    }
                if (sel != selection) return@launch
                loaded = score
                _ui.update {
                    it.copy(
                        measures = score.measures,
                        repeats =
                            score.played
                                ?.groupingBy { m -> m.measure }
                                ?.eachCount()
                                ?.filterValues { n -> n > 1 }
                                .orEmpty(),
                        performanceOrder = score.performance?.linear == false,
                        pitches = score.pitches,
                        loading = false,
                    )
                }
                restartPractice()
                viewport?.let(::render)
            }
    }

    /**
     * Imports a user's score (AN9) and selects it. [open] is called off the main thread; failures
     * are shown in [AppUiState.importError] and leave the current score as it is.
     */
    fun importScore(
        displayName: () -> String,
        open: () -> InputStream,
    ) {
        imports++
        _ui.update { it.copy(importing = true, importError = null) }
        scope.launch {
            try {
                val info = backend.importScore(displayName, open)
                val list = backend.listScores()
                _ui.update { it.copy(scores = list) }
                selectScore(info)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(importError = "Could not import the file: ${e.message ?: "the file could not be read"}") }
            } finally {
                imports--
                _ui.update { it.copy(importing = imports > 0) }
            }
        }
    }

    /**
     * Removes an imported score; if it was selected, the first score is selected instead. If removal
     * fails the error is shown and the list, selection and practice stay as they were.
     */
    fun deleteScore(info: ScoreInfo) {
        if (!info.imported) return
        scope.launch {
            try {
                backend.deleteScore(info)
                val list = backend.listScores()
                _ui.update { it.copy(scores = list, importError = null) }
                if (_ui.value.selected == info) list.firstOrNull()?.let(::selectScore)
                clearHistory(historyId(info))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                _ui.update { it.copy(importError = "Could not delete ${info.title}: ${e.message ?: "unknown error"}") }
            }
        }
    }

    fun dismissImportError() {
        _ui.update { it.copy(importError = null) }
    }

    /**
     * The score view could not draw [page] (for example AndroidSVG rejected it): the error is shown
     * rather than a silently blank page. A page from an engraving already replaced is ignored.
     */
    fun pageFailed(
        page: ScorePage,
        reason: String,
    ) {
        val index = _ui.value.pages.indexOfFirst { it === page }
        if (index < 0) return
        _ui.update { it.copy(error = "Could not draw page ${index + 1} of the score: $reason") }
    }

    /** Called by the score view with its size; re-engraves only when the size changes. */
    fun setViewport(
        widthDp: Int,
        heightDp: Int,
        scale: Int,
    ) {
        val v = Triple(widthDp, heightDp, scale)
        if (v == viewport) return
        viewport = v
        render(v)
    }

    private fun render(v: Triple<Int, Int, Int>) {
        val score = loaded ?: return
        val sel = selection

        fun current() = sel == selection && v == viewport
        renderJob?.cancel()
        renderJob =
            scope.launch {
                val pages =
                    try {
                        backend.render(score, v.first, v.second, v.third)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (e: Exception) {
                        if (current()) _ui.update { it.copy(error = e.message ?: "Could not engrave the score") }
                        return@launch
                    }
                if (!current()) return@launch
                _ui.update { it.copy(pages = pages, engraving = it.engraving + 1) }
            }
    }

    /** Follows the measure of [event] (R8.11); nothing changes while the demo leads or without an event. */
    private fun follow(event: ExpectedEvent?) {
        if (_ui.value.demoPlaying) return
        loaded?.measureIdOf(event)?.let { m -> _ui.update { it.copy(followMeasure = m) } }
    }

    /** The user scrolled the score by hand: it stays where they put it until [resumeFollow]. */
    fun pauseFollow() {
        _ui.update { it.copy(following = false) }
    }

    fun resumeFollow() {
        _ui.update { it.copy(following = true) }
    }

    /** The event practice is at now: the wait cursor or the next tempo event. */
    private fun practiceEvent(): ExpectedEvent? =
        if (_ui.value.mode == PracticeMode.TEMPO) tempo.view.value?.nextEvent else practice.view.value?.current

    fun setHands(hands: HandSelection) {
        _ui.update { it.copy(hands = hands) }
        restartPractice()
    }

    fun setSection(section: Section?) {
        _ui.update { it.copy(section = section) }
        restartPractice()
    }

    fun setGoal(goal: Int) {
        _ui.update { it.copy(goal = goal.coerceIn(1, 20)) }
        restartPractice()
    }

    /** The expected events of the selected hands and section, in order; empty while nothing is loaded. */
    fun sectionEvents(): List<ExpectedEvent> {
        val score = loaded ?: return emptyList()
        val s = _ui.value
        val events = score.events(s.hands)
        return s.section?.select(events) ?: events
    }

    fun restartPractice() {
        stopDemo()
        val score = loaded ?: return
        val s = _ui.value
        val events = score.events(s.hands)
        val inSection = sectionEvents()
        // A new run starts at the section's start, so the view follows again.
        _ui.update { it.copy(report = null, tempoReport = null, following = true) }
        stopTempo()
        if (inSection.isEmpty()) {
            practice.stop()
            _ui.update { it.copy(error = "No notes to play in this section for the selected hand") }
            return
        }
        _ui.update { it.copy(error = null) }
        if (s.mode == PracticeMode.TEMPO) {
            practice.stop()
            val countIn = score.measureQuartersAt(inSection.first())?.let(TempoSession::countInFromQuarters)
            tempo.prepare(events, s.section, score.tempoMap.first().bpm, s.tempoPercent, countIn, score.tempoMap)
        } else {
            practice.start(events, s.section, s.goal)
        }
        follow(practiceEvent())
    }

    fun setMode(mode: PracticeMode) {
        if (mode == _ui.value.mode) return
        _ui.update { it.copy(mode = mode) }
        restartPractice()
    }

    fun setTempoPercent(percent: Int) {
        _ui.update { it.copy(tempoPercent = percent.coerceIn(TempoSession.MIN_PERCENT, TempoSession.MAX_PERCENT)) }
        if (_ui.value.mode == PracticeMode.TEMPO) restartPractice()
    }

    fun setMetronome(on: Boolean) {
        _ui.update { it.copy(metronome = on) }
    }

    /**
     * Starts the prepared tempo run: count-in clicks, then the metronome if it is on, all through
     * the synth. Clicks never affect grading (R6.3). A synth that cannot start is shown, but the run
     * still starts so it can be played with the visual count-in.
     */
    fun startTempo() {
        val s = _ui.value
        if (s.mode != PracticeMode.TEMPO || s.demoPlaying) return
        val v = tempo.view.value ?: return
        if (v.started) return
        _ui.update { it.copy(audioError = synth.start(), tempoReport = null) }
        tempo.begin()
        tempoJob =
            scope.launch {
                var click = 0
                try {
                    while (true) {
                        tempo.tick()
                        val now = tempo.view.value ?: break
                        if (now.finished) break
                        val song = tempo.songTime() ?: break
                        while (click * v.beatMs <= song) {
                            // A click more than a moment late (the app was busy) is skipped, not played late.
                            if ((click < v.countInBeats || _ui.value.metronome) && song - click * v.beatMs < 60) {
                                click(accent = click % v.countInBeats.coerceAtLeast(1) == 0)
                            }
                            click++
                        }
                        delay(TEMPO_TICK_MS)
                    }
                } finally {
                    synth.noteOff(CLICK_ACCENT)
                    synth.noteOff(CLICK)
                }
            }
    }

    private fun click(accent: Boolean) {
        val pitch = if (accent) CLICK_ACCENT else CLICK
        synth.noteOn(pitch, if (accent) 110 else 75)
        scope.launch {
            delay(40)
            synth.noteOff(pitch)
        }
    }

    private fun stopTempo() {
        tempoJob?.cancel()
        tempoJob = null
        tempo.stop()
    }

    fun togglePause() {
        if (_ui.value.demoPlaying) return
        if (_ui.value.mode == PracticeMode.TEMPO) {
            val t = tempo.view.value ?: return
            if (t.paused) tempo.resume() else tempo.pause()
            return
        }
        val v = practice.view.value ?: return
        if (v.paused) practice.resume() else practice.pause()
    }

    fun showReport() {
        if (_ui.value.mode == PracticeMode.TEMPO) {
            _ui.update { it.copy(tempoReport = tempo.report()) }
        } else {
            _ui.update { it.copy(report = practice.report()) }
        }
    }

    fun dismissReport() {
        _ui.update { it.copy(report = null, tempoReport = null) }
    }

    /** On-screen keyboard: same path as MIDI input (D1), plus the built-in sound. */
    fun onScreenKey(
        pitch: Int,
        down: Boolean,
    ) {
        val t = clockMs()
        if (down) {
            synth.noteOn(pitch, 90)
            onKey(KeyEvent.Played(pitch, 90, t))
        } else {
            synth.noteOff(pitch)
            onKey(KeyEvent.Released(pitch, t))
        }
    }

    private fun onKey(key: KeyEvent) {
        if (_ui.value.demoPlaying) return
        if (_ui.value.mode == PracticeMode.TEMPO) tempo.onKey(key) else practice.onKey(key)
    }

    fun setDemoTempo(factor: Double) {
        _ui.update { it.copy(demoTempo = factor.coerceIn(PerformanceScore.MIN_DEMO_SPEED, 2.0)) }
    }

    fun toggleDemo() {
        if (_ui.value.demoPlaying) {
            stopDemo()
            return
        }
        val score = loaded ?: return
        val piano =
            when (val out = pianoOut.value) {
                is PianoOutput.Unavailable -> return _ui.update { it.copy(pianoError = cannotPlay(out.reason)) }
                is PianoOutput.Ready ->
                    out.also { ready ->
                        ready.notes.failure.value
                            ?.let { reason -> return _ui.update { it.copy(pianoError = cannotPlay(reason)) } }
                    }
                PianoOutput.None -> null
            }
        // Retry the audio output each time, and never show a silent demo as playing.
        if (piano == null) {
            synth.start()?.let { error ->
                _ui.update { it.copy(audioError = error) }
                return
            }
        }
        val s = _ui.value
        val steps = demoSteps(score)
        if (steps.isEmpty()) {
            _ui.update { it.copy(audioError = null, error = "No notes to play in this section for the selected hand") }
            return
        }
        // A tempo run cannot wait for the demo: it is set back to its start.
        if (s.mode == PracticeMode.TEMPO && tempo.view.value?.started == true) restartPractice()
        val token = ++demoToken
        demoWasPaused = practice.view.value?.paused == true
        practice.pause()
        synchronized(demoLock) {
            demoPiano = piano
            demoOut = piano?.notes ?: synth
            demoLiveRun = token
        }
        _ui.update { it.copy(audioError = null, demoPlaying = true, demoOnPiano = piano != null, following = true) }
        demoJob =
            scope.launch {
                try {
                    withContext(demoContext) {
                        demoPlayer(token).play(steps) { ids, m ->
                            scope.launch {
                                if (token == demoToken) {
                                    _ui.update { it.copy(demoHighlight = ids, followMeasure = m ?: it.followMeasure) }
                                }
                            }
                        }
                    }
                } finally {
                    if (token == demoToken) {
                        // The player's final release has been sent: its outcome is read before the run retires.
                        val played = demoPiano
                        endDemo()
                        played?.let(::demoEndedOn)
                    }
                }
            }
    }

    /** What the demo plays now for the loaded score, hands, tempo and section. */
    internal fun demoSteps(score: LoadedScore? = loaded): List<DemoStep> {
        val s = _ui.value
        score ?: return emptyList()
        val played = score.played ?: return DemoSchedule.build(score.timemap, score.mei, score.pitches, s.hands, s.demoTempo, s.section?.from, s.section?.to)
        return DemoSchedule.build(score.timemap, score.mei, score.pitches, s.hands, played, score.tempoMap, s.demoTempo, s.section)
    }

    private fun stopDemo() {
        demoJob?.cancel()
        demoJob = null
        synchronized(demoLock) { demoLiveRun = 0 }
        if (_ui.value.demoPlaying) {
            val piano = demoPiano
            demoOut.allNotesOff()
            endDemo()
            piano?.let(::demoEndedOn)
        }
    }

    /**
     * A demo on [piano] ended and released its notes: notes left sounding are reported, and a
     * message that did not reach the piano (on its open connection) is shown, as no demo is left
     * playing for [pianoFailed] to stop.
     */
    private fun demoEndedOn(piano: PianoOutput.Ready) {
        checkRelease(piano)
        val reason = piano.notes.failure.value ?: return
        if (pianoOut.value === piano && _ui.value.pianoError == null) {
            _ui.update { it.copy(pianoError = "The demo on ${piano.name} ended with an error: $reason. $RECONNECT_HINT") }
        }
    }

    /** The piano the demo played on went away: release its notes and carry on with local sound. */
    private fun demoToDevice() {
        val piano = demoPiano
        synchronized(demoLock) {
            demoOut.allNotesOff()
            demoPiano = null
            demoOut = synth
        }
        piano?.let(::checkRelease)
        synth.start()?.let { error ->
            stopDemo()
            _ui.update { it.copy(audioError = error) }
            return
        }
        _ui.update { it.copy(demoOnPiano = false) }
    }

    /**
     * After a release on [piano]: notes still sounding there are reported (and stay reported after
     * it disconnects); a release that got all notes off through clears a report about that piano.
     */
    private fun checkRelease(piano: PianoOutput.Ready) {
        val owner: Any = piano.identity ?: piano
        when {
            piano.notes.stuck -> {
                val reason = piano.notes.failure.value ?: "all notes off did not reach it"
                val hint =
                    if (piano.identity != null) {
                        "Reconnect it to silence them."
                    } else {
                        "Switch it off and on to silence them; it cannot be recognised when reconnected."
                    }
                stuckOwners[owner] = "Notes may still sound on ${piano.name}: $reason. $hint"
                publishStuck()
            }
            piano.notes.released == true && stuckOwners.remove(owner) != null -> publishStuck()
        }
    }

    private fun publishStuck() {
        _ui.update { it.copy(pianoStuckNotes = stuckOwners.values.joinToString("\n").ifEmpty { null }) }
    }

    /** The user dealt with the notes left sounding (for example by switching the piano off). */
    fun dismissStuckNotes() {
        stuckOwners.clear()
        publishStuck()
    }

    /**
     * A message did not reach [piano]: a demo playing on it stops (nothing shows as playing that
     * is not heard) and the error says so. Notes left sounding are reported by [checkRelease].
     */
    private fun pianoFailed(
        piano: PianoOutput.Ready,
        reason: String,
    ) {
        // A connection being closed fails its sends; the output collector moves the demo instead.
        if (_ui.value.demoPlaying && demoPiano === piano && pianoOut.value === piano) {
            stopDemo()
            _ui.update { it.copy(pianoError = "The demo stopped: $reason. $RECONNECT_HINT") }
        }
    }

    private fun cannotPlay(reason: String) = "The demo cannot play on the piano: $reason. $RECONNECT_HINT"

    /** The app left the screen: a demo stops and releases its notes (AN14). */
    fun onBackground() = stopDemo()

    private fun endDemo() {
        demoToken++
        synchronized(demoLock) {
            demoLiveRun = 0
            demoOut = synth
            demoPiano = null
        }
        _ui.update { it.copy(demoPlaying = false, demoOnPiano = false, demoHighlight = emptySet()) }
        if (!demoWasPaused) practice.resume()
        follow(practiceEvent())
    }

    private fun record(report: PracticeReport) {
        val s = _ui.value
        val info = s.selected ?: return
        val entry =
            PracticeHistory.entry(
                id = UUID.randomUUID().toString(),
                scoreId = historyId(info),
                scoreTitle = info.title,
                hands = s.hands,
                section = s.section,
                goal = s.goal,
                report = report,
                finishedAtMs = wallClockMs(),
            ) ?: return
        _history.update { PracticeHistory.add(it, entry) }
        saveHistory()
    }

    fun deleteHistoryEntry(id: String) {
        if (!historyLoaded.isCompleted) removedEntries += id
        _history.update { all -> all.filter { it.id != id } }
        saveHistory()
    }

    /** Removes every saved session of one score. */
    fun clearHistory(scoreId: String) {
        if (!historyLoaded.isCompleted) removedScores += scoreId
        if (_history.value.none { it.scoreId == scoreId }) return
        _history.update { all -> all.filter { it.scoreId != scoreId } }
        saveHistory()
    }

    fun dismissHistoryError() {
        _ui.update { it.copy(historyError = null) }
    }

    private fun saveHistory() {
        scope.launch {
            if (!historyLoaded.await()) return@launch
            historyWrites.withLock {
                try {
                    historyStore.save(_history.value)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    _ui.update { it.copy(historyError = "Could not save the practice history: ${e.message ?: "unknown error"}") }
                }
            }
        }
    }

    fun close() {
        stopDemo()
        tempoJob?.cancel()
        loadJob?.cancel()
        renderJob?.cancel()
        synth.stop()
    }
}
