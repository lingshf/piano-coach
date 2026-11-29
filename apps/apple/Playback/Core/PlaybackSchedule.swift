import Practice
import ScoreCore

/// One note the demo plays, in score milliseconds at the written tempo.
public struct ScheduledNote: Sendable, Equatable {
    public var startMs: Double
    public var endMs: Double
    public var pitch: UInt8
    public var noteID: String
}

/// Notes sounding from a moment on, for the follow-along highlight.
public struct HighlightFrame: Sendable, Equatable {
    public var timeMs: Double
    public var noteIDs: [String]
}

/// Where a measure starts, in score milliseconds at the written tempo.
public struct MeasureMark: Sendable, Equatable {
    public var timeMs: Double
    /// The MEI `measure` id.
    public var measureID: String
}

/// Demo playback plan built from the Verovio timemap. Tied notes sound once, for the whole tie.
/// Demo playback never counts as a pass (docs/domain.md, glossary).
public struct PlaybackSchedule: Sendable {
    public private(set) var notes: [ScheduledNote] = []
    public private(set) var frames: [HighlightFrame] = []
    /// Measure starts in time order, including measures where nothing sounds.
    public private(set) var measures: [MeasureMark] = []
    public private(set) var durationMs: Double = 0

    public init(timemap: [TimemapEntry], mei: MEIIndex, pitches: [String: UInt8], hands: HandSelection = .both) {
        var onTime: [String: Double] = [:]
        var offTime: [String: Double] = [:]
        for entry in timemap {
            for id in entry.on ?? [] where onTime[id] == nil { onTime[id] = entry.tstamp }
            for id in entry.off ?? [] { offTime[id] = entry.tstamp }
            durationMs = max(durationMs, entry.tstamp)
            if let measure = entry.measureOn {
                measures.append(MeasureMark(timeMs: entry.tstamp, measureID: measure))
            }
            let visible = (entry.on ?? []).filter { id in mei.staffOfNote[id].map(hands.staves.contains) ?? false }
            if !visible.isEmpty {
                frames.append(HighlightFrame(timeMs: entry.tstamp, noteIDs: visible))
            }
        }
        for (id, start) in onTime where !mei.tieEnds.contains(id) {
            guard let pitch = pitches[id], let staff = mei.staffOfNote[id], hands.staves.contains(staff) else {
                continue
            }
            var last = id
            var seen: Set<String> = [id]
            while let next = mei.tieTargets[last], seen.insert(next).inserted {
                last = next
            }
            let end = offTime[last] ?? offTime[id] ?? start
            notes.append(ScheduledNote(startMs: start, endMs: max(end, start), pitch: pitch, noteID: id))
        }
        notes.sort { ($0.startMs, $0.pitch) < ($1.startMs, $1.pitch) }
    }

    /// Index of the last frame starting at or before `timeMs`.
    public func frameIndex(at timeMs: Double) -> Int? {
        Self.lastIndex(count: frames.count, atOrBefore: timeMs) { frames[$0].timeMs }
    }

    /// The measure being played at `timeMs`, from the playback position rather than the last note, so
    /// a silent measure or an opening rest is still current. `nil` before the first measure starts.
    public func measureID(at timeMs: Double) -> String? {
        Self.lastIndex(count: measures.count, atOrBefore: timeMs) { measures[$0].timeMs }.map { measures[$0].measureID }
    }

    private static func lastIndex(count: Int, atOrBefore timeMs: Double, time: (Int) -> Double) -> Int? {
        var low = 0
        var high = count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if time(mid) <= timeMs {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }

    /// Notes already started and still held at `timeMs`, to re-sound them when playback resumes.
    public func notesSounding(at timeMs: Double) -> [ScheduledNote] {
        notes.filter { $0.startMs < timeMs && $0.endMs > timeMs }
    }
}
