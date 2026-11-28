import CoreMIDI
import Foundation
import InputCore
import Observation
import os

/// A simulated piano for testing without the FP-10 (Devices ▸ Testing, or launch with `-fakePiano YES`).
///
/// It publishes a CoreMIDI virtual source and destination, so the app finds and connects to it through
/// the same `MIDIManager` path as a real device. Scripts play note-on/off through the source; unplugging
/// removes both endpoints (a disconnect); notes the app sends to the destination are recorded.
@MainActor
@Observable
final class FakePiano {
    static let enabledKey = "fakePiano"
    static let sourceName = "Fake Piano"
    static let destinationName = "Fake Piano (demo out)"
    // Fixed so a reconnect is recognised as the same device, like a real piano's unique ID.
    private static let sourceID: MIDIUniqueID = 0x4650_4E31
    private static let destinationID: MIDIUniqueID = 0x4650_4E32

    private(set) var isPlugged = false
    private(set) var playing: String?
    /// Note-on messages sent by scripts since launch.
    private(set) var sentNotes = 0
    /// Everything the app sent to the fake piano (the demo through the piano).
    private(set) var received: [NoteMessage] = []
    private(set) var error: String?

    /// Script `start`/`pause`/`resume` steps, which a player would do on screen.
    @ObservationIgnored var onControl: ((FakePianoScript.Action) -> Void)?
    /// Called after the endpoints change, so device lists refresh even if a notification is late.
    @ObservationIgnored var onTopologyChange: (() -> Void)?

    @ObservationIgnored private var client = MIDIClientRef()
    @ObservationIgnored private var source = MIDIEndpointRef()
    @ObservationIgnored private var destination = MIDIEndpointRef()
    @ObservationIgnored private var playTask: Task<Void, Never>?
    /// Bumped on plug-in, unplug and clear; destination messages read while an older value was current
    /// are dropped, so nothing queued before a clear or a replug is recorded.
    @ObservationIgnored private let recordGeneration = OSAllocatedUnfairLock(initialState: 0)

    var receivedNoteOns: Int {
        received.count(where: { if case .on = $0 { true } else { false } })
    }

    /// What the app sent, in order: `+60` note-on, `-60` note-off.
    var receivedLog: String {
        received.map {
            switch $0 {
            case .on(let pitch, let velocity): velocity > 0 ? "+\(pitch)" : "-\(pitch)"
            case .off(let pitch): "-\(pitch)"
            }
        }
        .joined(separator: " ")
    }

    func plugIn() {
        guard !isPlugged else { return }
        if client == 0 {
            let status = MIDIClientCreateWithBlock("PianoCoach Fake Piano" as CFString, &client, nil)
            guard status == noErr else {
                error = "Could not create the fake piano (\(status))."
                return
            }
        }
        bumpRecordGeneration()
        let generationLock = recordGeneration
        var status = MIDISourceCreateWithProtocol(client, Self.sourceName as CFString, ._1_0, &source)
        if status == noErr {
            MIDIObjectSetIntegerProperty(source, kMIDIPropertyUniqueID, Self.sourceID)
            status = MIDIDestinationCreateWithProtocol(
                client, Self.destinationName as CFString, ._1_0, &destination
            ) { @Sendable [weak self] list, _ in
                let messages = MIDIManager.decode(list)
                guard !messages.isEmpty else { return }
                let generation = generationLock.withLock { $0 }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self?.record(messages, generation: generation) }
                }
            }
        }
        guard status == noErr else {
            error = "Could not create the fake piano endpoints (\(status))."
            disposeEndpoints()
            return
        }
        MIDIObjectSetIntegerProperty(destination, kMIDIPropertyUniqueID, Self.destinationID)
        error = nil
        isPlugged = true
        onTopologyChange?()
    }

    /// Simulates pulling the cable: both endpoints disappear.
    func unplug() {
        stop()
        bumpRecordGeneration()
        disposeEndpoints()
        isPlugged = false
        onTopologyChange?()
    }

    func play(_ script: FakePianoScript) {
        stop()
        guard isPlugged else {
            error = "Plug in the fake piano first."
            return
        }
        playing = script.name
        playTask = Task { [weak self] in
            let clock = ContinuousClock()
            let begin = clock.now
            for step in script.steps {
                try? await clock.sleep(until: begin + .milliseconds(step.atMs))
                guard !Task.isCancelled, let self else { return }
                self.perform(step.action)
            }
            self?.playing = nil
        }
    }

    func stop() {
        playTask?.cancel()
        playTask = nil
        playing = nil
    }

    func clearReceived() {
        bumpRecordGeneration()
        received.removeAll()
    }

    private func record(_ messages: [NoteMessage], generation: Int) {
        guard isPlugged, generation == recordGeneration.withLock({ $0 }) else { return }
        received += messages
    }

    private func bumpRecordGeneration() {
        recordGeneration.withLock { $0 += 1 }
    }

    private func perform(_ action: FakePianoScript.Action) {
        switch action {
        case .start, .pause, .resume:
            onControl?(action)
        case .noteOn, .noteOff:
            guard isPlugged else { return }
            if case .noteOn = action { sentNotes += 1 }
            let status = sendFromSource(action.midiWords)
            if status != noErr { error = "Could not send from the fake piano (\(status))." }
        }
    }

    private func sendFromSource(_ words: [UInt32]) -> OSStatus {
        var list = MIDIEventList()
        return withUnsafeMutablePointer(to: &list) { pointer -> OSStatus in
            let packet = MIDIEventListInit(pointer, ._1_0)
            let added = words.withUnsafeBufferPointer { buffer in
                MIDIEventListAdd(
                    pointer, MemoryLayout<MIDIEventList>.size, packet, 0, buffer.count, buffer.baseAddress!)
            }
            guard added != nil else { return OSStatus(kMIDIMessageSendErr) }
            return MIDIReceivedEventList(source, pointer)
        }
    }

    private func disposeEndpoints() {
        if source != 0 { MIDIEndpointDispose(source) }
        if destination != 0 { MIDIEndpointDispose(destination) }
        source = 0
        destination = 0
    }

    /// The input of each bundled fixture in `folder` (`practice` or `tempo`), as raw MIDI. Played into
    /// the open score, not the fixture's own expected events, so this is not a fixture replay.
    static func fixtureScripts(folder: String) -> [FakePianoScript] {
        (Bundle.main.urls(forResourcesWithExtension: "json", subdirectory: folder) ?? [])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .compactMap { url in
                let name = "\(folder)/\(url.deletingPathExtension().lastPathComponent)"
                return (try? Data(contentsOf: url)).flatMap { try? FakePianoScript(name: name, fixtureJSON: $0) }
            }
    }
}
