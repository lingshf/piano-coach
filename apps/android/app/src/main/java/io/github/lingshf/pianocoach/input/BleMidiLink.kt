package io.github.lingshf.pianocoach.input

import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothStatusCodes
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.SystemClock
import androidx.core.content.ContextCompat
import pianocoach.input.BleMidiOutCheck
import pianocoach.input.BleMidiOutCheck.Outcome
import java.util.UUID

/**
 * Pairs a BLE-MIDI piano and checks that it takes MIDI from this device (D8, R7; see
 * [BleMidiOutCheck]). Android MIDI writes carry no acknowledgement, so the check uses its own GATT
 * client on the same link: one write with response to the MIDI characteristic. Callbacks arrive
 * on [handler], each at most once.
 */
internal class BleMidiLink(
    private val context: Context,
    private val handler: Handler,
) {
    /**
     * Makes sure [device] is paired before MIDI is written to it (an unpaired FP-10 drops every
     * write), asking for pairing when it is not; [done] gets whether it is paired.
     */
    @SuppressLint("MissingPermission")
    fun pair(
        device: BluetoothDevice,
        done: (Boolean) -> Unit,
    ) {
        if (device.bondState == BluetoothDevice.BOND_BONDED) return done(true)
        val token = Any()
        var finished = false
        lateinit var receiver: BroadcastReceiver

        fun finish(paired: Boolean) {
            if (finished) return
            finished = true
            handler.removeCallbacksAndMessages(token)
            runCatching { context.unregisterReceiver(receiver) }
            done(paired)
        }
        receiver =
            object : BroadcastReceiver() {
                override fun onReceive(
                    c: Context,
                    intent: Intent,
                ) {
                    if (bluetoothDevice(intent)?.address != device.address) return
                    when (intent.getIntExtra(BluetoothDevice.EXTRA_BOND_STATE, BluetoothDevice.ERROR)) {
                        BluetoothDevice.BOND_BONDED -> finish(true)
                        BluetoothDevice.BOND_NONE -> finish(false)
                    }
                }
            }
        ContextCompat.registerReceiver(
            context,
            receiver,
            IntentFilter(BluetoothDevice.ACTION_BOND_STATE_CHANGED),
            null,
            handler,
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        handler.postAtTime({ finish(device.bondState == BluetoothDevice.BOND_BONDED) }, token, SystemClock.uptimeMillis() + PAIR_MILLIS)
        if (device.bondState != BluetoothDevice.BOND_BONDING && !runCatching { device.createBond() }.getOrDefault(false)) {
            finish(device.bondState == BluetoothDevice.BOND_BONDED)
        }
    }

    /** Writes [BleMidiOutCheck.PACKET] with response to [device]'s MIDI characteristic; [done] gets the outcome. */
    @SuppressLint("MissingPermission")
    fun check(
        device: BluetoothDevice,
        done: (Outcome) -> Unit,
    ) {
        val token = Any()
        var finished = false
        var gatt: BluetoothGatt? = null

        fun finish(outcome: Outcome) {
            if (finished) return
            finished = true
            handler.removeCallbacksAndMessages(token)
            gatt?.let {
                runCatching { it.disconnect() }
                runCatching { it.close() }
            }
            done(outcome)
        }
        val callback =
            object : BluetoothGattCallback() {
                override fun onConnectionStateChange(
                    g: BluetoothGatt,
                    status: Int,
                    newState: Int,
                ) = post {
                    when {
                        newState == BluetoothProfile.STATE_CONNECTED ->
                            if (!g.discoverServices()) finish(Outcome.NotChecked("its services could not be read"))
                        newState == BluetoothProfile.STATE_DISCONNECTED -> finish(Outcome.NoAnswer)
                    }
                }

                override fun onServicesDiscovered(
                    g: BluetoothGatt,
                    status: Int,
                ) = post {
                    val ch = g.getService(MidiInput.BLE_MIDI_SERVICE)?.getCharacteristic(BLE_MIDI_DATA)
                    when {
                        status != BluetoothGatt.GATT_SUCCESS -> finish(Outcome.NotChecked("its services could not be read (status $status)"))
                        ch == null -> finish(Outcome.NotChecked("it has no BLE-MIDI characteristic"))
                        ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE == 0 -> finish(Outcome.AckNotSupported)
                        !write(g, ch) -> finish(Outcome.NotChecked("the test write could not be sent"))
                    }
                }

                override fun onCharacteristicWrite(
                    g: BluetoothGatt,
                    ch: BluetoothGattCharacteristic,
                    status: Int,
                ) = post {
                    finish(if (status == BluetoothGatt.GATT_SUCCESS) Outcome.Acknowledged else Outcome.Rejected(status))
                }

                private fun post(block: () -> Unit) {
                    handler.post(block)
                }
            }
        handler.postAtTime({ finish(Outcome.NoAnswer) }, token, SystemClock.uptimeMillis() + CHECK_MILLIS)
        gatt =
            runCatching { device.connectGatt(context, false, callback, BluetoothDevice.TRANSPORT_LE) }
                .getOrElse { return finish(Outcome.NotChecked(it.message ?: it::class.java.simpleName)) }
                ?: return finish(Outcome.NotChecked("it could not be reached"))
    }

    @SuppressLint("MissingPermission")
    @Suppress("DEPRECATION")
    private fun write(
        g: BluetoothGatt,
        ch: BluetoothGattCharacteristic,
    ): Boolean =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            g.writeCharacteristic(ch, BleMidiOutCheck.PACKET, BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT) == BluetoothStatusCodes.SUCCESS
        } else {
            ch.writeType = BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
            ch.value = BleMidiOutCheck.PACKET
            g.writeCharacteristic(ch)
        }

    companion object {
        /** BLE-MIDI data I/O characteristic (MIDI Association BLE-MIDI specification). */
        val BLE_MIDI_DATA: UUID = UUID.fromString("7772E5DB-3868-4112-A1A9-F2669D106BF3")

        /** The user may have to confirm pairing on this device. */
        private const val PAIR_MILLIS = 30_000L
        private const val CHECK_MILLIS = 8_000L

        @Suppress("DEPRECATION")
        private fun bluetoothDevice(intent: Intent): BluetoothDevice? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
            } else {
                intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
            }
    }
}
