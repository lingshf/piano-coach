package io.github.lingshf.pianocoach.playback

/**
 * Plays on a connected piano over MIDI out (AN14): MIDI 1.0 note messages on channel 1, as raw
 * bytes or, for a MIDI 2.0 connection, as UMP MIDI 1.0 channel voice packets. It never makes a
 * local sound. [allNotesOff] releases every note it started and then sends CC123 (All Notes Off).
 * [send] failures (a port that went away) are ignored. Thread-safe.
 */
class MidiNoteOut(private val ump: Boolean = false, private val send: (ByteArray) -> Unit) : Synth {
    private val sounding = LinkedHashSet<Int>()

    override fun start(): String? = null

    override fun stop() = allNotesOff()

    override fun noteOn(
        pitch: Int,
        velocity: Int,
    ) = synchronized(this) {
        sounding += pitch
        message(NOTE_ON, pitch, velocity.coerceIn(1, 127))
    }

    override fun noteOff(pitch: Int) =
        synchronized(this) {
            sounding -= pitch
            message(NOTE_OFF, pitch, 0)
        }

    override fun allNotesOff() =
        synchronized(this) {
            sounding.toList().forEach { message(NOTE_OFF, it, 0) }
            sounding.clear()
            message(CONTROL_CHANGE, ALL_NOTES_OFF, 0)
        }

    private fun message(
        status: Int,
        data1: Int,
        data2: Int,
    ) {
        val bytes =
            if (ump) {
                // UMP message type 2 (MIDI 1.0 channel voice), group 0, big-endian word.
                byteArrayOf(0x20, status.toByte(), data1.toByte(), data2.toByte())
            } else {
                byteArrayOf(status.toByte(), data1.toByte(), data2.toByte())
            }
        runCatching { send(bytes) }
    }

    companion object {
        const val NOTE_ON = 0x90
        const val NOTE_OFF = 0x80
        const val CONTROL_CHANGE = 0xB0
        const val ALL_NOTES_OFF = 123
    }
}
