package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.playback.MidiNoteOut
import org.junit.Assert.assertEquals
import org.junit.Test

class MidiNoteOutTest {
    private fun sent(
        ump: Boolean,
        play: MidiNoteOut.() -> Unit,
    ): List<List<Int>> {
        val out = mutableListOf<List<Int>>()
        MidiNoteOut(ump) { b -> out += b.map { it.toInt() and 0xFF } }.play()
        return out
    }

    @Test
    fun allNotesOffReleasesWhatIsStillSoundingThenSendsCc123() {
        val bytes =
            sent(false) {
                noteOn(60, 80)
                noteOn(64, 0)
                noteOff(60)
                noteOn(67, 90)
                allNotesOff()
            }
        assertEquals(
            listOf(
                listOf(0x90, 60, 80),
                listOf(0x90, 64, 1),
                listOf(0x80, 60, 0),
                listOf(0x90, 67, 90),
                listOf(0x80, 64, 0),
                listOf(0x80, 67, 0),
                listOf(0xB0, 123, 0),
            ),
            bytes,
        )
    }

    @Test
    fun umpConnectionsGetMidi1ChannelVoicePackets() {
        assertEquals(
            listOf(listOf(0x20, 0x90, 60, 80), listOf(0x20, 0x80, 60, 0), listOf(0x20, 0xB0, 123, 0)),
            sent(true) {
                noteOn(60, 80)
                allNotesOff()
            },
        )
    }

    @Test
    fun aFailingPortDoesNotThrow() {
        MidiNoteOut { error("port closed") }.apply {
            noteOn(60, 80)
            allNotesOff()
        }
    }
}
