package io.github.lingshf.pianocoach

import android.Manifest
import android.app.Application
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import io.github.lingshf.pianocoach.input.MidiInput
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Before
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config

/** M0 on #50: a pending BLE pairing must not outlive its owner (close, disconnect, timeout). */
@RunWith(AndroidJUnit4::class)
@Config(sdk = [34])
class BleMidiLinkTest {
    private val app = ApplicationProvider.getApplicationContext<Application>()
    private lateinit var input: MidiInput
    private var closed = false

    @Before
    fun setUp() {
        shadowOf(app).grantPermissions(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
        input = MidiInput(app)
    }

    @After
    fun tearDown() {
        if (!closed) input.close()
        input.handler.looper.thread
            .join(3000)
    }

    private fun receivers() = shadowOf(app).registeredReceivers.size

    @Suppress("DEPRECATION")
    private fun bondingDevice(): BluetoothDevice =
        BluetoothAdapter.getDefaultAdapter().getRemoteDevice("AA:BB:CC:DD:EE:02").also {
            shadowOf(it).setBondState(BluetoothDevice.BOND_BONDING)
        }

    private fun idle() = shadowOf(input.handler.looper).idle()

    @Test
    fun closingDuringPairingReleasesTheBondReceiver() {
        val before = receivers()
        val calls = mutableListOf<Boolean>()
        input.handler.post { input.ble.pair(bondingDevice(), input.ble.current) { calls += it } }
        idle()
        assertEquals("the pending pair registered its receiver", before + 1, receivers())

        input.close()
        closed = true

        assertEquals(before, receivers())
        assertEquals(0, input.ble.pendingCount)
        assertEquals("a cancelled pair opens nothing", emptyList<Boolean>(), calls)
    }

    @Test
    fun disconnectingDuringPairingReleasesTheReceiverAndAPairQueuedBeforeItNeverStarts() {
        val before = receivers()
        val stale = input.ble.current
        input.handler.post { input.ble.pair(bondingDevice(), stale) { } }
        idle()
        input.disconnect()
        assertEquals(before, receivers())

        var called = false
        input.handler.post { input.ble.pair(bondingDevice(), stale) { called = true } }
        idle()
        assertEquals("a pair from before the disconnect registers nothing", before, receivers())
        assertFalse(called)
    }

    @Test
    fun aPairingThatTimesOutReleasesItsReceiver() {
        val before = receivers()
        var paired: Boolean? = null
        input.handler.post { input.ble.pair(bondingDevice(), input.ble.current) { paired = it } }
        idle()
        assertEquals(before + 1, receivers())

        shadowOf(input.handler.looper).idleFor(java.time.Duration.ofSeconds(31))

        assertEquals(before, receivers())
        assertEquals(false, paired)
        assertEquals(0, input.ble.pendingCount)
    }
}
