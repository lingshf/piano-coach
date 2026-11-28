package io.github.lingshf.pianocoach.input

import android.Manifest
import android.annotation.SuppressLint
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanFilter
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.Context
import android.content.pm.PackageManager
import android.media.midi.MidiDevice
import android.media.midi.MidiDeviceInfo
import android.media.midi.MidiManager
import android.media.midi.MidiOutputPort
import android.media.midi.MidiReceiver
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelUuid
import androidx.core.content.ContextCompat
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import pianocoach.input.ConnectionGate
import pianocoach.input.ConnectionKeyEvent
import pianocoach.input.KeyEvent
import pianocoach.input.Midi1Decoder
import pianocoach.input.UmpDecoder

enum class SourceKind { USB, BLUETOOTH, OTHER }

/** A MIDI source the user can pick. Nothing is opened until [MidiInput.connect] (D5). */
data class MidiSource(
    val key: String,
    val name: String,
    val kind: SourceKind,
    val ump: Boolean = false,
    internal val info: MidiDeviceInfo? = null,
    internal val bluetooth: BluetoothDevice? = null,
)

sealed interface ConnectionState {
    data object None : ConnectionState
    data class Connecting(val name: String) : ConnectionState
    data class Connected(val name: String) : ConnectionState
    /** The selected device went away. It is reported and never silently replaced (D5). */
    data class Lost(val name: String) : ConnectionState
    data class Failed(val name: String, val reason: String) : ConnectionState
}

/**
 * Input context on Android: discovers MIDI sources (USB, already-paired MIDI services and
 * BLE-MIDI peripherals found by our own scan), opens only the one the user picks, and turns
 * its bytes into [KeyEvent]s. It never grades notes.
 */
class MidiInput(private val context: Context) {
    private val midi = context.getSystemService(MidiManager::class.java)
    private val handlerThread = HandlerThread("midi-input").apply { start() }
    private val handler = Handler(handlerThread.looper)

    private val attached = MutableStateFlow<List<MidiSource>>(emptyList())
    private val scanned = MutableStateFlow<List<MidiSource>>(emptyList())
    private val _sources = MutableStateFlow<List<MidiSource>>(emptyList())
    val sources: StateFlow<List<MidiSource>> = _sources.asStateFlow()

    private val _state = MutableStateFlow<ConnectionState>(ConnectionState.None)
    val state: StateFlow<ConnectionState> = _state.asStateFlow()

    private val _scanning = MutableStateFlow(false)
    val scanning: StateFlow<Boolean> = _scanning.asStateFlow()

    private val gate = ConnectionGate()
    private val _keys = MutableSharedFlow<ConnectionKeyEvent>(extraBufferCapacity = 512)

    /** Played/released keys from the open connection only; checked when consumed, so queued notes from an old connection are dropped (R2.3). */
    val keys: Flow<KeyEvent> = _keys.filter { gate.accepts(it.connection) }.map { it.event }

    val available: Boolean get() = midi != null

    private var device: MidiDevice? = null
    private var port: MidiOutputPort? = null
    private var connectedInfoId: Int? = null
    private var connectedName: String? = null
    private var connectGeneration = 0

    private val deviceCallback = object : MidiManager.DeviceCallback() {
        override fun onDeviceAdded(device: MidiDeviceInfo) = refreshAttached()
        override fun onDeviceRemoved(device: MidiDeviceInfo) {
            refreshAttached()
            if (device.id == connectedInfoId) {
                val name = connectedName ?: displayName(device)
                closeConnection()
                _state.value = ConnectionState.Lost(name)
            }
        }
    }

    init {
        midi?.let {
            @Suppress("DEPRECATION")
            it.registerDeviceCallback(deviceCallback, handler)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                it.registerDeviceCallback(MidiManager.TRANSPORT_UNIVERSAL_MIDI_PACKETS, { r -> handler.post(r) }, deviceCallback)
            }
            refreshAttached()
        }
    }

    private fun refreshAttached() {
        val m = midi ?: return
        @Suppress("DEPRECATION")
        val bytes = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            m.getDevicesForTransport(MidiManager.TRANSPORT_MIDI_BYTE_STREAM).toList() else m.devices.toList()
        val ump = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
            m.getDevicesForTransport(MidiManager.TRANSPORT_UNIVERSAL_MIDI_PACKETS).toList() else emptyList()
        attached.value = (bytes.map { it to false } + ump.map { it to true })
            .filter { (info, _) -> info.outputPortCount > 0 }
            .map { (info, isUmp) ->
                MidiSource(
                    key = "midi:${info.id}:${if (isUmp) "ump" else "bytes"}",
                    name = displayName(info) + if (isUmp) " (MIDI 2.0)" else "",
                    kind = when (info.type) {
                        MidiDeviceInfo.TYPE_USB -> SourceKind.USB
                        MidiDeviceInfo.TYPE_BLUETOOTH -> SourceKind.BLUETOOTH
                        else -> SourceKind.OTHER
                    },
                    ump = isUmp,
                    info = info,
                )
            }
        publish()
    }

    private fun publish() {
        val a = attached.value
        val attachedAddresses = a.mapNotNull { it.info?.properties?.getParcelable<BluetoothDevice>(MidiDeviceInfo.PROPERTY_BLUETOOTH_DEVICE)?.address }
        _sources.value = a + scanned.value.filter { it.bluetooth?.address !in attachedAddresses }
    }

    // --- Bluetooth LE MIDI scan --------------------------------------------------------------

    fun hasBluetoothPermissions(): Boolean = bluetoothPermissions().all {
        ContextCompat.checkSelfPermission(context, it) == PackageManager.PERMISSION_GRANTED
    }

    private val scanCallback = object : ScanCallback() {
        @SuppressLint("MissingPermission")
        override fun onScanResult(callbackType: Int, result: ScanResult) {
            val dev = result.device
            val name = result.scanRecord?.deviceName ?: runCatching { dev.name }.getOrNull() ?: dev.address
            scanned.update { list ->
                if (list.any { it.bluetooth?.address == dev.address }) list
                else list + MidiSource("ble:${dev.address}", name, SourceKind.BLUETOOTH, bluetooth = dev)
            }
            publish()
        }

        override fun onScanFailed(errorCode: Int) {
            _scanning.value = false
        }
    }

    @SuppressLint("MissingPermission")
    fun startBluetoothScan(): Boolean {
        if (!hasBluetoothPermissions()) return false
        val scanner = context.getSystemService(BluetoothManager::class.java)?.adapter?.takeIf { it.isEnabled }?.bluetoothLeScanner
            ?: return false
        scanned.value = emptyList()
        publish()
        val filter = ScanFilter.Builder().setServiceUuid(ParcelUuid(BLE_MIDI_SERVICE)).build()
        val settings = ScanSettings.Builder().setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY).build()
        scanner.startScan(listOf(filter), settings, scanCallback)
        _scanning.value = true
        handler.postDelayed({ stopBluetoothScan() }, SCAN_MILLIS)
        return true
    }

    @SuppressLint("MissingPermission")
    fun stopBluetoothScan() {
        if (!_scanning.value) return
        runCatching {
            context.getSystemService(BluetoothManager::class.java)?.adapter?.bluetoothLeScanner?.stopScan(scanCallback)
        }
        _scanning.value = false
    }

    // --- Explicit connection -------------------------------------------------------------------

    @SuppressLint("MissingPermission")
    fun connect(source: MidiSource) {
        val m = midi ?: return
        stopBluetoothScan()
        closeConnection()
        val generation = ++connectGeneration
        _state.value = ConnectionState.Connecting(source.name)
        val listener = MidiManager.OnDeviceOpenedListener { opened ->
            if (generation != connectGeneration) { opened?.close(); return@OnDeviceOpenedListener }
            if (opened == null) {
                _state.value = ConnectionState.Failed(source.name, "the device could not be opened")
                return@OnDeviceOpenedListener
            }
            val info = opened.info
            val portIndex = info.ports.firstOrNull { it.type == MidiDeviceInfo.PortInfo.TYPE_OUTPUT }?.portNumber ?: 0
            val out = opened.openOutputPort(portIndex)
            if (out == null) {
                opened.close()
                _state.value = ConnectionState.Failed(source.name, "the device is busy")
                return@OnDeviceOpenedListener
            }
            out.connect(receiverFor(source.ump, gate.connect()))
            device = opened
            port = out
            connectedInfoId = info.id
            connectedName = source.name
            _state.value = ConnectionState.Connected(source.name)
        }
        when {
            source.info != null -> m.openDevice(source.info, listener, handler)
            source.bluetooth != null -> {
                if (!hasBluetoothPermissions()) {
                    _state.value = ConnectionState.Failed(source.name, "Bluetooth permission is missing")
                    return
                }
                m.openBluetoothDevice(source.bluetooth, listener, handler)
            }
        }
    }

    fun disconnect() {
        connectGeneration++
        closeConnection()
        _state.value = ConnectionState.None
    }

    private fun closeConnection() {
        gate.disconnect()
        runCatching { port?.close() }
        runCatching { device?.close() }
        port = null
        device = null
        connectedInfoId = null
        connectedName = null
    }

    private fun receiverFor(ump: Boolean, connection: Int): MidiReceiver = if (ump) {
        object : MidiReceiver() {
            override fun onSend(msg: ByteArray, offset: Int, count: Int, timestamp: Long) {
                UmpDecoder.decode(UmpDecoder.fromBytes(msg, offset, count), timestamp / 1_000_000)
                    .forEach { _keys.tryEmit(ConnectionKeyEvent(connection, it)) }
            }
        }
    } else {
        val decoder = Midi1Decoder()
        object : MidiReceiver() {
            override fun onSend(msg: ByteArray, offset: Int, count: Int, timestamp: Long) {
                decoder.decode(msg, offset, count, timestamp / 1_000_000)
                    .forEach { _keys.tryEmit(ConnectionKeyEvent(connection, it)) }
            }
        }
    }

    fun close() {
        stopBluetoothScan()
        disconnect()
        midi?.unregisterDeviceCallback(deviceCallback)
        handlerThread.quitSafely()
    }

    companion object {
        /** BLE-MIDI service UUID from the MIDI Association's BLE-MIDI specification. */
        val BLE_MIDI_SERVICE: java.util.UUID = java.util.UUID.fromString("03B80E5A-EDE8-4B33-A751-6CE34EC4C700")
        private const val SCAN_MILLIS = 15_000L

        fun bluetoothPermissions(): Array<String> =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
                arrayOf(Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.BLUETOOTH_CONNECT)
            else arrayOf(Manifest.permission.ACCESS_FINE_LOCATION)

        private fun displayName(info: MidiDeviceInfo): String {
            val p = info.properties
            return p.getString(MidiDeviceInfo.PROPERTY_NAME)
                ?: listOfNotNull(p.getString(MidiDeviceInfo.PROPERTY_MANUFACTURER), p.getString(MidiDeviceInfo.PROPERTY_PRODUCT)).joinToString(" ")
                    .ifEmpty { "MIDI device ${info.id}" }
        }
    }
}
