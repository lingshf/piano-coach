import Foundation

/// A timed performance for the fake piano, the simulated test device: note-on/off messages plus the
/// `start`, `pause` and `resume` steps of `fixtures/practice` and `fixtures/tempo`.
public struct FakePianoScript: Sendable, Equatable {
    public enum Action: Sendable, Equatable {
        case start, pause, resume
        /// Sent as-is, so velocity 0 reaches the app as a note-on and exercises R2.
        case noteOn(pitch: UInt8, velocity: UInt8)
        case noteOff(pitch: UInt8)

        /// MIDI 1.0 UMP words for a note action; empty for the control steps, which the player
        /// does on screen rather than on the piano.
        public var midiWords: [UInt32] {
            switch self {
            case .noteOn(let pitch, let velocity): [MIDIEncoder.noteOn(pitch: pitch, velocity: velocity)]
            case .noteOff(let pitch): [MIDIEncoder.noteOff(pitch: pitch)]
            case .start, .pause, .resume: []
            }
        }
    }

    public struct Step: Sendable, Equatable {
        /// Milliseconds after the script starts.
        public var atMs: Int64
        public var action: Action

        public init(atMs: Int64, action: Action) {
            self.atMs = atMs
            self.action = action
        }
    }

    public enum ParseError: Error, Equatable {
        case unknownStep(String)
        case missingPitch(index: Int)
    }

    public var name: String
    /// Sorted by time; steps at the same time keep their order.
    public private(set) var steps: [Step]

    public init(name: String, steps: [Step]) {
        self.name = name
        self.steps = steps.enumerated().sorted { ($0.element.atMs, $0.offset) < ($1.element.atMs, $1.offset) }
            .map(\.element)
    }

    /// Reads the `input` steps of a practice or tempo fixture. Times are kept as written; a note-on
    /// without a velocity uses 64.
    public init(name: String, fixtureJSON data: Data) throws {
        struct File: Decodable {
            struct Row: Decodable {
                var t: Int64
                var type: String
                var pitch: UInt8?
                var velocity: UInt8?
            }
            var input: [Row]
        }
        let rows = try JSONDecoder().decode(File.self, from: data).input
        let steps = try rows.enumerated().map { index, row -> Step in
            let action: Action
            switch row.type {
            case "start": action = .start
            case "pause": action = .pause
            case "resume": action = .resume
            case "on", "off":
                guard let pitch = row.pitch else { throw ParseError.missingPitch(index: index) }
                action = row.type == "on" ? .noteOn(pitch: pitch, velocity: row.velocity ?? 64) : .noteOff(pitch: pitch)
            default: throw ParseError.unknownStep(row.type)
            }
            return Step(atMs: row.t, action: action)
        }
        self.init(name: name, steps: steps)
    }

    /// Plays `chords` in order, one every `gapMs`, with the notes of a chord `rollMs` apart and all
    /// released just before the next chord. With `wrongBefore`, one wrong note (a pitch not in that
    /// chord) is played and released just before chord `wrongBefore`.
    public static func playAlong(
        name: String, chords: [[UInt8]], gapMs: Int64 = 350, rollMs: Int64 = 20, wrongBefore: Int? = nil
    ) -> FakePianoScript {
        var steps: [Step] = []
        var time: Int64 = 0
        for (index, chord) in chords.enumerated() {
            if index == wrongBefore, let wrong = wrongPitch(avoiding: chord) {
                steps.append(Step(atMs: time, action: .noteOn(pitch: wrong, velocity: 80)))
                steps.append(Step(atMs: time + gapMs / 3, action: .noteOff(pitch: wrong)))
                time += gapMs / 2
            }
            for (offset, pitch) in chord.enumerated() {
                steps.append(Step(atMs: time + Int64(offset) * rollMs, action: .noteOn(pitch: pitch, velocity: 80)))
            }
            for pitch in chord {
                steps.append(Step(atMs: time + gapMs - 10, action: .noteOff(pitch: pitch)))
            }
            time += gapMs
        }
        return FakePianoScript(name: name, steps: steps)
    }

    /// Starts a tempo-mode session, then plays each chord at its due time (song milliseconds after
    /// `start`), releasing it just before the next one. With `wrongBefore`, one wrong note is played
    /// halfway between the previous chord and chord `wrongBefore`.
    public static func inTime(
        name: String, chords: [[UInt8]], dueMs: [Double], wrongBefore: Int? = nil
    ) -> FakePianoScript {
        var steps = [Step(atMs: 0, action: .start)]
        let due = dueMs.map { Int64($0.rounded()) }
        for (index, chord) in chords.enumerated() where index < due.count {
            let next = index + 1 < due.count ? due[index + 1] : due[index] + 500
            if index == wrongBefore, let wrong = wrongPitch(avoiding: chord) {
                let previous = index > 0 ? due[index - 1] : 0
                let at = (previous + due[index]) / 2
                steps.append(Step(atMs: at, action: .noteOn(pitch: wrong, velocity: 80)))
                steps.append(Step(atMs: at + 30, action: .noteOff(pitch: wrong)))
            }
            for pitch in chord {
                steps.append(Step(atMs: due[index], action: .noteOn(pitch: pitch, velocity: 80)))
                steps.append(Step(atMs: max(due[index] + 1, next - 10), action: .noteOff(pitch: pitch)))
            }
        }
        return FakePianoScript(name: name, steps: steps)
    }

    /// Time of the last step.
    public var durationMs: Int64 { steps.last?.atMs ?? 0 }

    private static func wrongPitch(avoiding chord: [UInt8]) -> UInt8? {
        let low = chord.min() ?? 60
        return [low &- 1, low &+ 1, low &+ 2].first { $0 <= 127 && !chord.contains($0) }
    }
}
