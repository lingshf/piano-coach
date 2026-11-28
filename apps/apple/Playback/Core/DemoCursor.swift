/// A note to start or stop on a `NoteOutput`.
public enum NoteAction: Sendable, Hashable {
    case on(pitch: UInt8)
    case off(pitch: UInt8)
}

/// The demo's position in a `PlaybackSchedule` and the notes it has sounded. Platform-free so the
/// pause/resume and seek behaviour is tested with a fake output; `DemoPlayer` only applies the actions.
public struct DemoCursor: Sendable {
    public let schedule: PlaybackSchedule
    public private(set) var positionMs: Double = 0
    public private(set) var sounding: Set<UInt8> = []

    private struct Cue: Sendable {
        var timeMs: Double
        var isOn: Bool
        var pitch: UInt8
    }

    private let cues: [Cue]
    private var nextCue = 0

    public init(schedule: PlaybackSchedule) {
        self.schedule = schedule
        // Releases sort before attacks at the same time so repeated pitches re-strike.
        cues = schedule.notes
            .flatMap { note in
                [
                    Cue(timeMs: note.startMs, isOn: true, pitch: note.pitch),
                    Cue(timeMs: note.endMs, isOn: false, pitch: note.pitch),
                ]
            }
            .sorted { ($0.timeMs, $0.isOn ? 1 : 0) < ($1.timeMs, $1.isOn ? 1 : 0) }
    }

    public var isAtEnd: Bool { positionMs >= schedule.durationMs }

    /// Moves forward to `ms`, returning the note changes due on the way.
    public mutating func advance(to ms: Double) -> [NoteAction] {
        positionMs = max(positionMs, ms)
        var actions: [NoteAction] = []
        while nextCue < cues.count, cues[nextCue].timeMs <= positionMs {
            let cue = cues[nextCue]
            if cue.isOn {
                actions.append(.on(pitch: cue.pitch))
                sounding.insert(cue.pitch)
            } else if sounding.remove(cue.pitch) != nil {
                actions.append(.off(pitch: cue.pitch))
            }
            nextCue += 1
        }
        return actions
    }

    /// Releases everything sounding; the position is kept.
    public mutating func silence() -> [NoteAction] {
        defer { sounding.removeAll() }
        return sounding.sorted().map { .off(pitch: $0) }
    }

    /// Strikes again the notes that are held at the current position, e.g. after a pause.
    /// Notes starting exactly here are struck again only if `advance` already played their onset;
    /// otherwise the next `advance` plays them, so they never sound twice.
    public mutating func resume() -> [NoteAction] {
        let onsetPlayed = cues[..<nextCue].contains { $0.isOn && $0.timeMs == positionMs }
        let held = schedule.notes.filter {
            $0.endMs > positionMs && ($0.startMs < positionMs || (onsetPlayed && $0.startMs == positionMs))
        }
        var actions: [NoteAction] = []
        for note in held where !sounding.contains(note.pitch) {
            actions.append(.on(pitch: note.pitch))
            sounding.insert(note.pitch)
        }
        return actions
    }

    /// Jumps to `ms`, releasing what was sounding.
    public mutating func seek(to ms: Double) -> [NoteAction] {
        let actions = silence()
        positionMs = ms
        nextCue = cues.firstIndex { $0.timeMs >= ms } ?? cues.count
        return actions
    }
}
