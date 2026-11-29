package io.github.lingshf.pianocoach

import android.os.Looper
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.input.ConnectionState
import io.github.lingshf.pianocoach.input.MidiInput
import io.github.lingshf.pianocoach.input.MidiSource
import io.github.lingshf.pianocoach.input.SourceKind
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.util.concurrent.CyclicBarrier

/**
 * The real [MidiInput] adapter: an open failure for an old request racing an explicit disconnect
 * must never leave the old device shown as Failed (reported on 2c5b4e4 by M0).
 */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34])
class MidiInputStateTest {
    private val input = MidiInput(ApplicationProvider.getApplicationContext())
    private val lifecycle =
        MidiInput::class.java
            .getDeclaredField("lifecycle")
            .apply { isAccessible = true }
            .get(input)
    private val request = lifecycle.javaClass.getMethod("request", Function0::class.java)
    private val fail =
        MidiInput::class.java
            .getDeclaredMethod("fail", Int::class.javaPrimitiveType, MidiSource::class.java, String::class.java)
            .apply { isAccessible = true }
    private val old = MidiSource("old", "old piano", SourceKind.USB)

    private fun newTicket(): Int = request.invoke(lifecycle, { }) as Int

    @Test
    fun aStaleOpenFailureAfterDisconnectIsNotShown() {
        val ticket = newTicket()
        input.disconnect()
        fail.invoke(input, ticket, old, "old open failed")
        shadowOf(Looper.getMainLooper()).idle()
        assertEquals(ConnectionState.None, input.state.value)
        input.close()
    }

    @Test
    fun anOpenFailureRacingDisconnectAlwaysEndsDisconnected() {
        repeat(300) {
            val ticket = newTicket()
            val start = CyclicBarrier(2)
            val callback =
                Thread {
                    start.await()
                    fail.invoke(input, ticket, old, "old open failed")
                }
            callback.start()
            start.await()
            input.disconnect()
            callback.join()
            shadowOf(Looper.getMainLooper()).idle()
            assertEquals("iteration $it", ConnectionState.None, input.state.value)
        }
        input.close()
    }

    @Test
    fun aPianoIsRecognisedByItsAddressOrSerialNumberNotItsName() {
        assertEquals("ble:AA:BB", MidiInput.deviceIdentity("aa:bb", "Roland", "FP-10", null))
        assertEquals("usb:6:Roland5:FP-103:123", MidiInput.deviceIdentity(null, "Roland", "FP-10", "123"))
        // Field contents never collide with another split of the same characters.
        val keys =
            listOf(
                Triple("A/B", "C", "123"),
                Triple("A", "B/C", "123"),
                Triple("A", "B", "C/123"),
                Triple("A", "B/C/1", "23"),
                Triple("1:A", "B", "1"),
                Triple("1", "A1:B", "1"),
                Triple("", "AB", "1"),
                Triple("AB", "", "1"),
            ).map { (m, p, s) -> MidiInput.deviceIdentity(null, m, p, s) }
        assertEquals(keys.size, keys.toSet().size)
        assertEquals(null, MidiInput.deviceIdentity(null, "Roland", "FP-10", " "))
    }
}
