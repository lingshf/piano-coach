package io.github.lingshf.pianocoach.playback

/** Oboe synth in libpianocoach_audio.so. Safe to call from any thread. */
object NativeSynth {
    private val loaded = runCatching { System.loadLibrary("pianocoach_audio") }.isSuccess

    fun start(): Boolean = loaded && nativeStart()
    fun stop() { if (loaded) nativeStop() }
    fun noteOn(pitch: Int, velocity: Int) { if (loaded) nativeNote(pitch, velocity.coerceIn(1, 127)) }
    fun noteOff(pitch: Int) { if (loaded) nativeNote(pitch, 0) }
    fun allNotesOff() { if (loaded) nativeNote(0, -1) }

    @JvmStatic private external fun nativeStart(): Boolean
    @JvmStatic private external fun nativeStop()
    @JvmStatic private external fun nativeNote(pitch: Int, velocity: Int)
}
