package pianocoach.input

/**
 * Whether a BLE-MIDI piano takes MIDI from this device (D8, R7). Some pianos (the Roland FP-10)
 * send notes to any connected device but drop every write from one they are not paired with: a
 * write without response "succeeds" locally and nothing sounds; only a write with response shows
 * the refusal (ATT Insufficient Authentication/Encryption). The app pairs the piano itself and then
 * checks its MIDI in with one acknowledged, harmless write ([PACKET], All Notes Off on channel 1).
 */
object BleMidiOutCheck {
    /** ATT error codes meaning the piano wants a paired (encrypted) link. */
    const val INSUFFICIENT_AUTHENTICATION = 0x05
    const val INSUFFICIENT_ENCRYPTION = 0x0F

    /**
     * ATT error codes meaning the characteristic takes no writes with response at all (Write Not
     * Permitted, Request Not Supported): the check cannot tell, and the demo is given to the piano.
     */
    const val WRITE_NOT_PERMITTED = 0x03
    const val REQUEST_NOT_SUPPORTED = 0x06

    /** The check write: one BLE-MIDI packet (header, timestamp) holding CC123 on channel 1. */
    val PACKET = byteArrayOf(0x80.toByte(), 0x80.toByte(), 0xB0.toByte(), 123, 0)

    /** How the check write ended. */
    sealed interface Outcome {
        /** The piano acknowledged it. */
        data object Acknowledged : Outcome

        /** The MIDI characteristic only takes writes without response, so nothing can be checked. */
        data object AckNotSupported : Outcome

        /** The piano answered with a failed [status] (an ATT error code, or a stack status above 0xFF). */
        data class Rejected(val status: Int) : Outcome

        /** No answer in time, or the link dropped before one. */
        data object NoAnswer : Outcome

        /** The check could not be made at all, for [reason]. */
        data class NotChecked(val reason: String) : Outcome
    }

    /**
     * The problem shown for the check's [outcome], or null if the demo can play on the piano. Only
     * an acknowledged write or an explicitly unsupported acknowledged write counts as usable; any
     * other outcome keeps its reason so the demo plays on this device. [paired] is whether the
     * piano was paired when the check ran.
     */
    fun problem(
        outcome: Outcome,
        paired: Boolean,
    ): String? =
        when (outcome) {
            Outcome.Acknowledged, Outcome.AckNotSupported -> null
            Outcome.NoAnswer -> "it did not answer a test MIDI write"
            is Outcome.NotChecked -> "its MIDI in could not be checked (${outcome.reason})"
            is Outcome.Rejected ->
                when (outcome.status) {
                    INSUFFICIENT_AUTHENTICATION, INSUFFICIENT_ENCRYPTION ->
                        if (paired) {
                            "it refuses MIDI from this device even though it is paired"
                        } else {
                            "it only takes MIDI from a paired device and pairing did not succeed"
                        }
                    WRITE_NOT_PERMITTED, REQUEST_NOT_SUPPORTED -> null
                    in 1..0xFF -> "it rejected a test MIDI write (ATT error 0x%02X)".format(outcome.status)
                    else -> "a test MIDI write failed (status ${outcome.status})"
                }
        }
}
