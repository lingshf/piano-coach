/// Tempo-mode practice over a section (rule R6): the score advances at a chosen tempo after a count-in,
/// following the score's tempo map, and each expected event is graded on time, early, late or missed.
/// Grace notes, ornament neighbours and arpeggios follow R8.9. Wait mode (`PracticeSession`) is
/// unaffected.
///
/// A value type with no platform dependencies: callers pass monotonic timestamps in milliseconds and
/// the session keeps its own song time, which runs only between `start` and the finish while not paused.
public struct TempoSession: Sendable {
    public static let onTimeMs = 100.0
    public static let acceptMs = 250.0
    public static let maxWrongNoteRecords = 1000
    public static let tempoPercentRange = 50...120
    public static let defaultMarkedBpm = 120.0
    /// How long before its event a grace note is still ignored (R8.9).
    public static let graceLeadMs = 500.0

    public enum Grade: String, Sendable, Equatable, CaseIterable {
        case onTime
        case early
        case late
        case missed
    }

    public enum Result: String, Sendable, Equatable {
        case match
        case wrong
        case ignored
        case onTime
        case early
        case late
    }

    public enum SetupError: Error, Equatable {
        case noExpectedEvents
        case invalidTempo
        case invalidCountIn
    }

    public let events: [ExpectedEvent]
    public let section: Section?
    public let markedBpm: Double
    /// Tempo changes at 100 % in performance order; one point at `markedBpm` without changes.
    public let tempoMap: [TempoPoint]
    public let tempoPercent: Int
    /// `tempoPercent` was kept inside `tempoPercentRange` (R6.1); a tempo-ladder step may be below it (R11.1).
    public let clampsTempo: Bool
    public let countInBeats: Int
    /// Quarter notes per minute at the first event after applying `tempoPercent`.
    public let bpm: Double
    public let beatMs: Double
    /// Song time at which each event is due.
    public let due: [Double]

    public private(set) var grades: [GradeRecord?]
    public private(set) var isStarted = false
    public private(set) var isPaused = false

    private var needed: [Set<UInt8>]
    /// The first matched note's offset per event, which grades an arpeggio (R8.9).
    private var firstOffset: [Double?]
    private var wrongPerEvent: [Int]
    private var errorsByMeasure: [Int: Int] = [:]
    private var wrongNotes: [TempoWrongNote] = []
    /// Running stretches of the song clock: monotonic start, song time at that start, monotonic end
    /// once paused. Played notes are mapped through these by their arrival stamp, so a note that
    /// arrived before a pause is graded at its own time even if it is handled after the pause.
    private var runs: [Run] = []
    private var finishedAt: Double?

    private struct Run: Sendable {
        var startMs: Int64
        var songStart: Double
        var endMs: Int64?
    }

    /// - Parameters:
    ///   - events: All expected events of the score for the chosen hands, in order.
    ///   - section: Measures to practise; `nil` means the whole score.
    ///   - markedBpm: The score's first marked tempo in quarter notes per minute.
    ///   - tempoMap: The score's tempo changes (R8.9); `nil` = `markedBpm` throughout.
    ///   - tempoPercent: Clamped to 50–120 unless `clampsTempo` is false.
    ///   - clampsTempo: False for a tempo-ladder step (R11.1), whose percent may be below 50; it must be
    ///     positive and at most 120.
    ///   - countInBeats: Quarter clicks before the first event; `nil` = the length in quarters of the
    ///     first selected event's measure, measured to the next measure of the whole score (4 when the
    ///     score has no later measure). Callers with the score's measure metadata should pass it.
    public init(
        events: [ExpectedEvent],
        section: Section? = nil,
        markedBpm: Double = defaultMarkedBpm,
        tempoMap: [TempoPoint]? = nil,
        tempoPercent: Int = 100,
        clampsTempo: Bool = true,
        countInBeats: Int? = nil
    ) throws(SetupError) {
        let selected = section.map { $0.select(events) } ?? events
        guard let first = selected.first else { throw .noExpectedEvents }
        guard markedBpm.isFinite, markedBpm > 0 else { throw .invalidTempo }
        let map = tempoMap ?? [TempoPoint(quarter: 0, bpm: markedBpm)]
        guard !map.isEmpty, map.allSatisfy({ $0.bpm.isFinite && $0.bpm > 0 && $0.quarter.isFinite }) else {
            throw .invalidTempo
        }
        let countIn = countInBeats ?? Self.quartersInMeasure(of: first, events: events)
        guard countIn >= 0 else { throw .invalidCountIn }
        self.events = selected
        self.section = section
        self.markedBpm = markedBpm
        self.tempoMap = map
        let lowest = clampsTempo ? Self.tempoPercentRange.lowerBound : 1
        guard clampsTempo || tempoPercent >= lowest else { throw .invalidTempo }
        self.tempoPercent = min(max(tempoPercent, lowest), Self.tempoPercentRange.upperBound)
        self.clampsTempo = clampsTempo
        self.countInBeats = countIn
        let scale = Double(self.tempoPercent) / 100
        bpm = map.bpm(atQuarter: first.quarter) * scale
        beatMs = 60_000 / bpm
        let base = map.milliseconds(atQuarter: first.quarter)
        due = selected.map { [beatMs] event in
            Double(countIn) * beatMs + (map.milliseconds(atQuarter: event.quarter) - base) / scale
        }
        grades = Array(repeating: nil, count: selected.count)
        needed = selected.map { Set($0.pitches) }
        firstOffset = Array(repeating: nil, count: selected.count)
        wrongPerEvent = Array(repeating: 0, count: selected.count)
    }

    /// Song time converted to metronome time: beats at the starting tempo, so clicks stretched by
    /// later tempo changes land on the score's beats. Before the first event it is song time.
    public func metronomeMs(atSongMs song: Double) -> Double {
        guard let first = events.first else { return song }
        let countInMs = Double(countInBeats) * beatMs
        guard song > countInMs else { return song }
        let scale = Double(tempoPercent) / 100
        // Invert milliseconds(atQuarter:) on the scaled map to get the quarter played at `song`.
        let target = tempoMap.milliseconds(atQuarter: first.quarter) + (song - countInMs) * scale
        var ms = 0.0
        var quarter = 0.0
        for (k, point) in tempoMap.enumerated() {
            let end = k + 1 < tempoMap.count ? tempoMap[k + 1].quarter : .infinity
            guard point.quarter < end else { continue }
            let span = (end - point.quarter) * 60_000 / point.bpm
            quarter = point.quarter
            if ms + span >= target || end == .infinity {
                quarter += (target - ms) * point.bpm / 60_000
                break
            }
            ms += span
        }
        return countInMs + (quarter - first.quarter) * beatMs
    }

    public var isFinished: Bool { finishedAt != nil }

    /// Song time of the count-in clicks; the first one is accented.
    public var countInClicks: [Double] {
        (0..<countInBeats).map { Double($0) * beatMs }
    }

    /// The first event not graded yet, for the cursor.
    public var nextEventIndex: Int? {
        grades.firstIndex { $0 == nil }
    }

    /// Song time at `time`, without changing the session.
    public func songTime(atMs time: Int64) -> Double {
        if let finishedAt { return finishedAt }
        guard let run = runs.last(where: { $0.startMs <= time }) ?? runs.first else { return 0 }
        let end = min(max(time, run.startMs), run.endMs ?? .max)
        return run.songStart + Double(end - run.startMs)
    }

    /// Song time of a note that arrived at `time`, or `nil` when the clock was not running then
    /// (before the start or while paused).
    private func runningSongTime(atMs time: Int64) -> Double? {
        guard let run = runs.last(where: { $0.startMs <= time }) else { return nil }
        if let end = run.endMs, time > end { return nil }
        return run.songStart + Double(time - run.startMs)
    }

    public mutating func start(atMs time: Int64) {
        guard !isStarted else { return }
        isStarted = true
        runs = [Run(startMs: time, songStart: 0)]
    }

    public mutating func pause(atMs time: Int64) {
        guard isStarted, !isPaused, !isFinished, let last = runs.indices.last else { return }
        runs[last].endMs = max(time, runs[last].startMs)
        isPaused = true
    }

    public mutating func resume(atMs time: Int64) {
        guard isPaused, !isFinished, let last = runs.last, let end = last.endMs else { return }
        isPaused = false
        runs.append(Run(startMs: max(time, end), songStart: last.songStart + Double(end - last.startMs)))
    }

    /// Grades events whose window has closed by `time` as missed (R6.6). Returns the newly missed indices.
    @discardableResult
    public mutating func update(atMs time: Int64) -> [Int] {
        guard isStarted, !isFinished else { return [] }
        return closeWindows(songTime(atMs: time))
    }

    /// Grades one played note (note-on with velocity > 0) at its arrival time. Releases are ignored in
    /// tempo mode, and so are notes that arrived before the start or while paused.
    public mutating func play(pitch: UInt8, atMs time: Int64) -> Result {
        guard isStarted, !isFinished, let now = runningSongTime(atMs: time) else { return .ignored }
        closeWindows(now)
        guard !isFinished else { return .ignored }
        let open = due.indices.filter { abs(now - due[$0]) <= Self.acceptMs }
        if let i = open.first(where: { grades[$0] == nil && needed[$0].contains(pitch) }) {
            needed[i].remove(pitch)
            var offset = now - due[i]
            if firstOffset[i] == nil { firstOffset[i] = offset }
            guard needed[i].isEmpty else { return .match }
            if events[i].arpeggio, let earliest = firstOffset[i] { offset = earliest }
            let grade: Grade =
                abs(offset) <= Self.onTimeMs ? .onTime : (offset < 0 ? .early : .late)
            record(grade, event: i, offset: offset, at: now)
            return Result(rawValue: grade.rawValue)!
        }
        if open.contains(where: { events[$0].pitches.contains(pitch) }) {
            return .ignored
        }
        for (i, event) in events.enumerated() {
            if event.graces.contains(pitch), due[i] - Self.graceLeadMs <= now, now <= due[i] + Self.acceptMs {
                return .ignored
            }
            let later = i + 1 < due.count ? due[i + 1] : due[i]
            if ExpectedEvent.nearOrnament(pitch, event.ornaments), due[i] - Self.acceptMs <= now,
                now <= max(due[i] + Self.acceptMs, later)
            {
                return .ignored
            }
        }
        recordWrongNote(pitch, at: now)
        return .wrong
    }

    /// Restarts from the beginning with the same setup.
    public mutating func restart() {
        self = try! TempoSession(
            events: events, section: section, markedBpm: markedBpm, tempoMap: tempoMap,
            tempoPercent: tempoPercent, clampsTempo: clampsTempo, countInBeats: countInBeats)
    }

    public mutating func report(atMs time: Int64) -> TempoReport {
        update(atMs: time)
        let graded = grades.compactMap { $0 }
        let hit = graded.filter { $0.grade != .missed }
        let offsets = hit.compactMap(\.offsetMs)
        let count = { (grade: Grade) in graded.count { $0.grade == grade } }
        return TempoReport(
            totalEvents: events.count,
            completedEvents: hit.count,
            firstTryEvents: hit.count { wrongPerEvent[$0.event] == 0 },
            wrongNoteCount: wrongPerEvent.reduce(0, +),
            elapsedMs: isStarted ? songTime(atMs: time) : 0,
            finished: isFinished,
            grades: graded,
            timing: TimingStats(
                onTime: count(.onTime),
                early: count(.early),
                late: count(.late),
                missed: count(.missed),
                meanOffsetMs: offsets.isEmpty ? 0 : offsets.reduce(0, +) / Double(offsets.count),
                meanAbsOffsetMs: offsets.isEmpty ? 0 : offsets.map(abs).reduce(0, +) / Double(offsets.count)
            ),
            wrongNotes: wrongNotes,
            measureErrors: errorsByMeasure.keys.sorted().map {
                MeasureErrors(measure: $0, errors: errorsByMeasure[$0]!)
            }
        )
    }

    // MARK: - Private

    @discardableResult
    private mutating func closeWindows(_ now: Double) -> [Int] {
        var missed: [Int] = []
        for i in due.indices where grades[i] == nil && due[i] + Self.acceptMs < now {
            record(.missed, event: i, offset: nil, at: due[i] + Self.acceptMs)
            missed.append(i)
        }
        return missed
    }

    private mutating func record(_ grade: Grade, event i: Int, offset: Double?, at songTime: Double) {
        let event = events[i]
        grades[i] = GradeRecord(event: i, measure: event.measure, beat: event.beat, grade: grade, offsetMs: offset)
        if !grades.contains(where: { $0 == nil }) {
            finishedAt = songTime
        }
    }

    private mutating func recordWrongNote(_ pitch: UInt8, at now: Double) {
        let nearest = due.indices.min { (abs(due[$0] - now), $0) < (abs(due[$1] - now), $1) }!
        let event = events[nearest]
        wrongPerEvent[nearest] += 1
        errorsByMeasure[event.measure, default: 0] += 1
        if wrongNotes.count < Self.maxWrongNoteRecords {
            wrongNotes.append(
                TempoWrongNote(
                    event: nearest, measure: event.measure, beat: event.beat, expected: event.pitches, played: pitch))
        }
    }

    /// Count-in beats for a measure `quarters` long: the quarters rounded, or 4 when unknown or odd.
    public static func countIn(measureQuarters quarters: Double?) -> Int {
        guard let quarters, quarters.isFinite else { return 4 }
        let beats = Int(quarters.rounded())
        return (1...12).contains(beats) ? beats : 4
    }

    /// The quarters from `first`'s measure start to the next measure's start in `events`.
    static func quartersInMeasure(of first: ExpectedEvent, events: [ExpectedEvent]) -> Int {
        guard let next = events.first(where: { $0.quarter > first.quarter && $0.measure != first.measure }) else {
            return 4
        }
        return countIn(measureQuarters: (next.quarter - (next.beat - 1)) - (first.quarter - (first.beat - 1)))
    }
}

public struct GradeRecord: Sendable, Equatable {
    /// Index of the expected event within the section.
    public var event: Int
    public var measure: Int
    public var beat: Double
    public var grade: TempoSession.Grade
    /// Played minus due, in song milliseconds; `nil` when missed.
    public var offsetMs: Double?
}

public struct TempoWrongNote: Sendable, Equatable {
    public var event: Int
    public var measure: Int
    public var beat: Double
    public var expected: [UInt8]
    public var played: UInt8
}

public struct TimingStats: Sendable, Equatable {
    public var onTime: Int
    public var early: Int
    public var late: Int
    public var missed: Int
    /// Over non-missed grades; 0 when none.
    public var meanOffsetMs: Double
    public var meanAbsOffsetMs: Double
}

public struct TempoReport: Sendable, Equatable {
    public var totalEvents: Int
    public var completedEvents: Int
    public var firstTryEvents: Int
    public var wrongNoteCount: Int
    public var elapsedMs: Double
    public var finished: Bool
    public var grades: [GradeRecord]
    public var timing: TimingStats
    public var wrongNotes: [TempoWrongNote]
    public var measureErrors: [MeasureErrors]

    /// First-try events over completed events; 1 when nothing is completed yet.
    public var accuracy: Double {
        completedEvents == 0 ? 1 : Double(firstTryEvents) / Double(completedEvents)
    }
}
