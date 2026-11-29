package io.github.lingshf.pianocoach.playback

/**
 * Whether the open piano can play the demo (AN14). Instances compare by identity, so each one
 * belongs to the connection that published it.
 */
sealed interface PianoOutput {
    /** No piano is open, or the open one has no MIDI in: the demo plays on this device. */
    data object None : PianoOutput

    /**
     * The MIDI in of the open piano, [name]: the demo plays on it. [identity] is a verified device
     * identity (Bluetooth address, USB serial number) that is the same when that piano is opened
     * again, or null when the device has none; [name] is only for display.
     */
    class Ready(val name: String, val identity: String?, val notes: MidiNoteOut) : PianoOutput

    /** The open piano has a MIDI in that could not be opened: the demo must not play anywhere. */
    class Unavailable(val reason: String) : PianoOutput
}
