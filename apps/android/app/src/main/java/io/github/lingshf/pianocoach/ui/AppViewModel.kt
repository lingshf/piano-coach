package io.github.lingshf.pianocoach.ui

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import io.github.lingshf.pianocoach.input.MidiInput
import io.github.lingshf.pianocoach.input.MidiSource
import io.github.lingshf.pianocoach.playback.NativeSynth
import io.github.lingshf.pianocoach.practice.PracticeController
import io.github.lingshf.pianocoach.score.ScoreEngine
import io.github.lingshf.pianocoach.score.ScoreInfo
import kotlinx.coroutines.flow.StateFlow
import pianocoach.practice.Section
import pianocoach.score.HandSelection

/** Binds [AppCore] to the Android adapters: Verovio, the Oboe synth and the MIDI input. */
class AppViewModel(app: Application) : AndroidViewModel(app) {
    val midi = MidiInput(app)
    private val core = AppCore(viewModelScope, ScoreEngine(app), NativeSynth, midi.keys)
    val practice: PracticeController get() = core.practice
    val ui: StateFlow<AppUiState> get() = core.ui

    fun selectScore(info: ScoreInfo) = core.selectScore(info)

    fun setViewport(
        widthDp: Int,
        heightDp: Int,
        scale: Int,
    ) = core.setViewport(widthDp, heightDp, scale)

    fun setHands(hands: HandSelection) = core.setHands(hands)

    fun setSection(section: Section?) = core.setSection(section)

    fun setGoal(goal: Int) = core.setGoal(goal)

    fun restartPractice() = core.restartPractice()

    fun togglePause() = core.togglePause()

    fun showReport() = core.showReport()

    fun dismissReport() = core.dismissReport()

    fun onScreenKey(
        pitch: Int,
        down: Boolean,
    ) = core.onScreenKey(pitch, down)

    fun setDemoTempo(factor: Double) = core.setDemoTempo(factor)

    fun toggleDemo() = core.toggleDemo()

    fun connect(source: MidiSource) = midi.connect(source)

    fun disconnect() = midi.disconnect()

    fun scanBluetooth(): Boolean = midi.startBluetoothScan()

    /** The user declined the Bluetooth permissions needed to scan. */
    fun bluetoothDenied() {
        midi.scanFailed("Bluetooth permission was denied, so Bluetooth MIDI devices cannot be found")
    }

    override fun onCleared() {
        core.close()
        midi.close()
    }
}
