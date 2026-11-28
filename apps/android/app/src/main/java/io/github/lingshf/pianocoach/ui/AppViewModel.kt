package io.github.lingshf.pianocoach.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import io.github.lingshf.pianocoach.input.MidiInput
import io.github.lingshf.pianocoach.input.MidiSource
import io.github.lingshf.pianocoach.playback.DemoPlayer
import io.github.lingshf.pianocoach.playback.DemoSchedule
import io.github.lingshf.pianocoach.playback.NativeSynth
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.score.LoadedScore
import io.github.lingshf.pianocoach.score.ScoreEngine
import io.github.lingshf.pianocoach.score.ScoreInfo
import io.github.lingshf.pianocoach.score.ScorePage
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.distinctUntilChangedBy
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import pianocoach.input.KeyEvent
import pianocoach.practice.PracticeReport
import pianocoach.practice.PracticeSession
import pianocoach.practice.Section
import pianocoach.score.HandSelection

data class AppUiState(
    val scores: List<ScoreInfo> = emptyList(),
    val selected: ScoreInfo? = null,
    val loading: Boolean = true,
    val error: String? = null,
    val pages: List<ScorePage> = emptyList(),
    val pitches: Map<String, Int> = emptyMap(),
    val measures: IntRange? = null,
    val hands: HandSelection = HandSelection.BOTH,
    val section: Section? = null,
    val goal: Int = PracticeSession.DEFAULT_GOAL,
    val currentPage: Int = 0,
    val demoPlaying: Boolean = false,
    val demoTempo: Double = 1.0,
    val demoHighlight: Set<String> = emptySet(),
    val report: PracticeReport? = null,
)

class AppViewModel(app: Application) : AndroidViewModel(app) {
    private val engine = ScoreEngine(app)
    val midi = MidiInput(app)
    val practice = PracticeController()
    private val demo = DemoPlayer()

    private val _ui = MutableStateFlow(AppUiState())
    val ui: StateFlow<AppUiState> = _ui.asStateFlow()

    private var loaded: LoadedScore? = null
    private var viewport: Triple<Int, Int, Int>? = null
    private var demoJob: Job? = null
    private var renderJob: Job? = null

    init {
        NativeSynth.start()
        viewModelScope.launch { midi.keys.collect(::onKey) }
        viewModelScope.launch {
            practice.view.filterNotNull().distinctUntilChangedBy { it.cursor to it.passNumber }.collect { v ->
                v.current.noteIds.firstOrNull()?.let { id ->
                    val page = engine.pageOf(id)
                    if (page >= 0) _ui.update { it.copy(currentPage = page) }
                }
                if (v.finished) _ui.update { it.copy(report = practice.report()) }
            }
        }
        viewModelScope.launch {
            runCatching { engine.listScores() }
                .onSuccess { list ->
                    _ui.update { it.copy(scores = list) }
                    list.firstOrNull()?.let(::selectScore) ?: _ui.update { it.copy(loading = false, error = "No scores bundled") }
                }
                .onFailure { e -> _ui.update { it.copy(loading = false, error = e.message) } }
        }
    }

    fun selectScore(info: ScoreInfo) {
        stopDemo()
        _ui.update { it.copy(selected = info, loading = true, error = null, pages = emptyList(), section = null, report = null) }
        viewModelScope.launch {
            runCatching { engine.load(info) }
                .onSuccess { score ->
                    loaded = score
                    _ui.update { it.copy(measures = score.measures, pitches = score.pitches, loading = false) }
                    restartPractice()
                    viewport?.let { render(it) }
                }
                .onFailure { e -> _ui.update { it.copy(loading = false, error = e.message ?: "Could not load the score") } }
        }
    }

    /** Called by the score view with its size; re-engraves only when the size changes. */
    fun setViewport(widthDp: Int, heightDp: Int, scale: Int) {
        val v = Triple(widthDp, heightDp, scale)
        if (v == viewport) return
        viewport = v
        if (loaded != null) render(v)
    }

    private fun render(v: Triple<Int, Int, Int>) {
        renderJob?.cancel()
        renderJob = viewModelScope.launch {
            runCatching { engine.render(v.first, v.second, v.third) }
                .onSuccess { pages -> _ui.update { it.copy(pages = pages) } }
                .onFailure { e -> _ui.update { it.copy(error = e.message) } }
        }
    }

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

    fun restartPractice() {
        val score = loaded ?: return
        val s = _ui.value
        val events = score.events(s.hands)
        val inSection = s.section?.let { sec -> events.filter { it.measure in sec.from..sec.to } } ?: events
        _ui.update { it.copy(report = null) }
        if (inSection.isEmpty()) {
            practice.stop()
            _ui.update { it.copy(error = "No notes to play in this section for the selected hand") }
            return
        }
        _ui.update { it.copy(error = null) }
        practice.start(events, s.section, s.goal)
    }

    fun togglePause() {
        val v = practice.view.value ?: return
        if (v.paused) practice.resume() else practice.pause()
    }

    fun showReport() { _ui.update { it.copy(report = practice.report()) } }
    fun dismissReport() { _ui.update { it.copy(report = null) } }

    /** On-screen keyboard: same path as MIDI input (D1), plus the built-in sound. */
    fun onScreenKey(pitch: Int, down: Boolean) {
        val t = System.nanoTime() / 1_000_000
        if (down) {
            NativeSynth.noteOn(pitch, 90)
            onKey(KeyEvent.Played(pitch, 90, t))
        } else {
            NativeSynth.noteOff(pitch)
            onKey(KeyEvent.Released(pitch, t))
        }
    }

    // Practice is paused during the demo, so it ignores keys then (R3); no rule lives here.
    private fun onKey(key: KeyEvent) {
        practice.onKey(key)
    }

    fun setDemoTempo(factor: Double) { _ui.update { it.copy(demoTempo = factor.coerceIn(0.25, 2.0)) } }

    fun toggleDemo() {
        if (demoJob?.isActive == true) { stopDemo(); return }
        val score = loaded ?: return
        val s = _ui.value
        val steps = DemoSchedule.build(score.timemap, score.mei, score.pitches, s.hands, s.demoTempo, s.section?.from, s.section?.to)
        val wasPaused = practice.view.value?.paused == true
        practice.pause()
        _ui.update { it.copy(demoPlaying = true) }
        demoJob = viewModelScope.launch {
            try {
                demo.play(steps) { ids -> _ui.update { it.copy(demoHighlight = ids) } }
            } finally {
                _ui.update { it.copy(demoPlaying = false, demoHighlight = emptySet()) }
                if (!wasPaused) practice.resume()
            }
        }
    }

    private fun stopDemo() { demoJob?.cancel() }

    fun connect(source: MidiSource) = midi.connect(source)
    fun disconnect() = midi.disconnect()
    fun scanBluetooth(): Boolean = midi.startBluetoothScan()

    override fun onCleared() {
        demoJob?.cancel()
        midi.close()
        NativeSynth.stop()
    }
}
