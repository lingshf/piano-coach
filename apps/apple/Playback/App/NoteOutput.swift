import AVFoundation
import InputCore

/// Where demo notes and on-screen keyboard notes sound: the device speaker or the piano over MIDI.
@MainActor
protocol NoteOutput: AnyObject {
    func noteOn(pitch: UInt8, velocity: UInt8)
    func noteOff(pitch: UInt8)
    func allNotesOff()
}

/// AVAudioEngine + AVAudioUnitSampler. Loads `Piano.sf2` from the bundle when present; otherwise
/// the sampler's built-in tone is used (no SoundFont is bundled yet, see docs/backlog.md).
@MainActor
final class SamplerOutput: NoteOutput {
    private let engine = AVAudioEngine()
    private let sampler = AVAudioUnitSampler()
    private var started = false
    private var sounding: Set<UInt8> = []

    init() {
        engine.attach(sampler)
        engine.connect(sampler, to: engine.mainMixerNode, format: nil)
        if let soundFont = Bundle.main.url(forResource: "Piano", withExtension: "sf2") {
            try? sampler.loadSoundBankInstrument(
                at: soundFont,
                program: 0,
                bankMSB: UInt8(kAUSampler_DefaultMelodicBankMSB),
                bankLSB: UInt8(kAUSampler_DefaultBankLSB)
            )
        }
    }

    private func startIfNeeded() {
        guard !started else { return }
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        do {
            try engine.start()
            started = true
        } catch {
            started = false
        }
    }

    func noteOn(pitch: UInt8, velocity: UInt8) {
        startIfNeeded()
        sampler.startNote(pitch, withVelocity: velocity, onChannel: 0)
        sounding.insert(pitch)
    }

    func noteOff(pitch: UInt8) {
        sampler.stopNote(pitch, onChannel: 0)
        sounding.remove(pitch)
    }

    func allNotesOff() {
        for pitch in sounding {
            sampler.stopNote(pitch, onChannel: 0)
        }
        sounding.removeAll()
    }
}

/// Sends notes to a MIDI destination, so the FP-10 itself plays the demo.
@MainActor
final class MIDIDeviceOutput: NoteOutput {
    private let midi: MIDIManager
    let destination: MIDIEndpointInfo

    init(midi: MIDIManager, destination: MIDIEndpointInfo) {
        self.midi = midi
        self.destination = destination
    }

    func noteOn(pitch: UInt8, velocity: UInt8) {
        midi.send([MIDIEncoder.noteOn(pitch: pitch, velocity: velocity)], to: destination.id)
    }

    func noteOff(pitch: UInt8) {
        midi.send([MIDIEncoder.noteOff(pitch: pitch)], to: destination.id)
    }

    func allNotesOff() {
        midi.send([MIDIEncoder.allNotesOff()], to: destination.id)
    }
}
