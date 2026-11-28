import CoreMIDI
import Foundation
import InputCore
import Observation

/// A MIDI source or destination as the system reports it.
struct MIDIEndpointInfo: Identifiable, Hashable, Sendable {
    /// `kMIDIPropertyUniqueID`, stable across reconnects of the same device.
    let id: MIDIUniqueID
    let name: String
    let isOffline: Bool
}

/// CoreMIDI client (UMP / `MIDIEventList` APIs). Inputs are only opened when the player picks a
/// device; nothing is connected automatically, including after a device returns.
@MainActor
@Observable
final class MIDIManager {
    enum ConnectionState: Equatable {
        case none
        case connected(MIDIEndpointInfo)
        /// The chosen device disappeared; practice must pause until the player reconnects.
        case lost(MIDIEndpointInfo)
    }

    private(set) var sources: [MIDIEndpointInfo] = []
    private(set) var destinations: [MIDIEndpointInfo] = []
    private(set) var connection: ConnectionState = .none
    private(set) var setupError: String?

    /// Called on the main actor for every decoded note message, in arrival order.
    @ObservationIgnored var onNote: ((NoteMessage) -> Void)?
    /// Called once when the connected source goes away.
    @ObservationIgnored var onConnectionLost: (() -> Void)?

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var inputPort = MIDIPortRef()
    @ObservationIgnored private var outputPort = MIDIPortRef()
    @ObservationIgnored private var connectedEndpoint: MIDIEndpointRef?

    private static let lastSourceKey = "midi.lastSourceName"

    /// Name of the device used last time, offered as a one-tap reconnect (never auto-opened).
    var lastSourceName: String? { UserDefaults.standard.string(forKey: Self.lastSourceKey) }

    init() {
        // CoreMIDI calls these blocks on its own threads, hence @Sendable and the hop to main.
        let status = MIDIClientCreateWithBlock("PianoCoach" as CFString, &client) { @Sendable [weak self] notification in
            let id = notification.pointee.messageID
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.handleSetupChange(id)
                }
            }
        }
        guard status == noErr else {
            setupError = "CoreMIDI is unavailable (\(status))."
            return
        }
        MIDIInputPortCreateWithProtocol(client, "Input" as CFString, ._1_0, &inputPort) { @Sendable [weak self] list, _ in
            let messages = Self.decode(list)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    messages.forEach { self.onNote?($0) }
                }
            }
        }
        MIDIOutputPortCreate(client, "Output" as CFString, &outputPort)
        refresh()
    }

    func refresh() {
        sources = (0..<MIDIGetNumberOfSources()).map { Self.info(MIDIGetSource($0)) }
        destinations = (0..<MIDIGetNumberOfDestinations()).map { Self.info(MIDIGetDestination($0)) }
        checkConnection()
    }

    func connect(_ source: MIDIEndpointInfo) {
        disconnect()
        guard let endpoint = Self.endpoint(source.id, sources: true) else {
            refresh()
            return
        }
        let status = MIDIPortConnectSource(inputPort, endpoint, nil)
        guard status == noErr else {
            setupError = "Could not open \(source.name) (\(status))."
            return
        }
        setupError = nil
        connectedEndpoint = endpoint
        connection = .connected(source)
        UserDefaults.standard.set(source.name, forKey: Self.lastSourceKey)
    }

    func disconnect() {
        if let endpoint = connectedEndpoint {
            MIDIPortDisconnectSource(inputPort, endpoint)
        }
        connectedEndpoint = nil
        connection = .none
    }

    /// Sends MIDI 1.0 UMP words to a destination, e.g. demo notes to the piano.
    func send(_ words: [UInt32], to destination: MIDIUniqueID) {
        guard !words.isEmpty, let endpoint = Self.endpoint(destination, sources: false) else { return }
        var list = MIDIEventList()
        withUnsafeMutablePointer(to: &list) { pointer in
            let packet: UnsafeMutablePointer<MIDIEventPacket> = MIDIEventListInit(pointer, ._1_0)
            words.withUnsafeBufferPointer { buffer in
                _ = MIDIEventListAdd(pointer, MemoryLayout<MIDIEventList>.size, packet, 0, buffer.count, buffer.baseAddress!)
            }
            _ = MIDISendEventList(outputPort, endpoint, pointer)
        }
    }

    // MARK: - Private

    private func handleSetupChange(_ id: MIDINotificationMessageID) {
        switch id {
        case .msgSetupChanged, .msgObjectAdded, .msgObjectRemoved, .msgPropertyChanged:
            refresh()
        default:
            break
        }
    }

    private func checkConnection() {
        guard case .connected(let device) = connection else { return }
        let present = sources.first { $0.id == device.id }
        if present == nil || present?.isOffline == true {
            if let endpoint = connectedEndpoint {
                MIDIPortDisconnectSource(inputPort, endpoint)
            }
            connectedEndpoint = nil
            connection = .lost(device)
            onConnectionLost?()
        }
    }

    private nonisolated static func decode(_ list: UnsafePointer<MIDIEventList>) -> [NoteMessage] {
        var messages: [NoteMessage] = []
        for packet in list.unsafeSequence() {
            let count = Int(packet.pointee.wordCount)
            let words = withUnsafeBytes(of: packet.pointee.words) { raw in
                Array(raw.bindMemory(to: UInt32.self).prefix(count))
            }
            messages += MIDIDecoder.decode(words: words)
        }
        return messages
    }

    private static func info(_ endpoint: MIDIEndpointRef) -> MIDIEndpointInfo {
        var uniqueID: MIDIUniqueID = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyUniqueID, &uniqueID)
        var offline: Int32 = 0
        MIDIObjectGetIntegerProperty(endpoint, kMIDIPropertyOffline, &offline)
        var name: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(endpoint, kMIDIPropertyDisplayName, &name)
        let display = name.map { $0.takeRetainedValue() as String } ?? "MIDI device"
        return MIDIEndpointInfo(id: uniqueID, name: display, isOffline: offline != 0)
    }

    private static func endpoint(_ uniqueID: MIDIUniqueID, sources: Bool) -> MIDIEndpointRef? {
        let count = sources ? MIDIGetNumberOfSources() : MIDIGetNumberOfDestinations()
        for index in 0..<count {
            let endpoint = sources ? MIDIGetSource(index) : MIDIGetDestination(index)
            if info(endpoint).id == uniqueID {
                return endpoint
            }
        }
        return nil
    }
}

/// Milliseconds on a monotonic clock, for Practice timestamps.
func monotonicMilliseconds() -> Int64 {
    Int64(ProcessInfo.processInfo.systemUptime * 1000)
}
