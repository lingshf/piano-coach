package pianocoach.input

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import pianocoach.input.BleMidiOutCheck.Outcome

class BleMidiOutCheckTest {
    private fun problem(
        outcome: Outcome,
        paired: Boolean = true,
    ) = BleMidiOutCheck.problem(outcome, paired)

    @Test
    fun onlyAnAcknowledgedOrExplicitlyUnsupportedWriteIsUsable() {
        assertNull(problem(Outcome.Acknowledged))
        assertNull(problem(Outcome.AckNotSupported))
        assertNull(problem(Outcome.Rejected(BleMidiOutCheck.WRITE_NOT_PERMITTED)))
        assertNull(problem(Outcome.Rejected(BleMidiOutCheck.REQUEST_NOT_SUPPORTED)))
    }

    @Test
    fun aRefusedOrUnansweredWriteKeepsItsCause() {
        assertEquals(
            "it only takes MIDI from a paired device and pairing did not succeed",
            problem(Outcome.Rejected(BleMidiOutCheck.INSUFFICIENT_AUTHENTICATION), paired = false),
        )
        assertEquals(
            "it refuses MIDI from this device even though it is paired",
            problem(Outcome.Rejected(BleMidiOutCheck.INSUFFICIENT_ENCRYPTION), paired = true),
        )
        assertEquals("it rejected a test MIDI write (ATT error 0x80)", problem(Outcome.Rejected(0x80)))
        assertEquals("a test MIDI write failed (status 257)", problem(Outcome.Rejected(257)))
        assertEquals("it did not answer a test MIDI write", problem(Outcome.NoAnswer))
        assertEquals("its MIDI in could not be checked (no BLE-MIDI service)", problem(Outcome.NotChecked("no BLE-MIDI service")))
    }

    @Test
    fun theCheckWriteIsOneBleMidiPacketHoldingAllNotesOff() {
        assertEquals(listOf(0x80, 0x80, 0xB0, 123, 0), BleMidiOutCheck.PACKET.map { it.toInt() and 0xFF })
    }
}
