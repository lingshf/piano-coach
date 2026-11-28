/// Tempo-mode practice over a section (rule R6): the score advances at a chosen tempo after a count-in,
/// and each expected event is graded on time, early, late or missed. Wait mode (`PracticeSession`) is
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
    public let tempoPercent: Int
    public let countInBeats: Int
    /// Quarter notes per minute after applying `tempoPercent`.
    public let bpm: Double
    public let beatMs: Double
    /// Song time at which each event is due.
    public let due: [Double]

    public private(set) var grades: [GradeRecord?]
    public private(set) var isStarted = false
    public private(set) var isPaused = false

    private var needed: [Set<UInt8>]
    private var wrongPerEvent: [Int]
    private var errorsByMeasure: [Int: Int] = [:]
    private var wrongNotes: [TempoWrongNote] = []
    private var songMs = 0.0
    private var runningSince: Int64?
    private var finishedAt: Double?

    /// - Parameters:
    ///   - events: All expected events of the score for the chosen hands, in order.
    ///   - section: Measures to practise; `nil` means the whole score.
    ///   - markedBpm: The score's first marked tempo in quarter notes per minute.
    ///   - tempoPercent: Clamped to 50–120.
    ///   - countInBeats: Quarter clicks before the first event; `nil` = the quarters of the first measure.
    public init(
        events: [ExpectedEvent],
        section: Section? = nil,
        markedBpm: Double = defaultMarkedBpm,
        tempoPercent: Int = 100,
        countInBeats: Int? = nil
    ) throws(SetupError) {
        let selected = section.map { section in events.filter { section.contains(measure: $0.measure) } } ?? events
        guard let first = selected.first else { throw .noExpectedEvents }
        guard markedBpm.isFinite, markedBpm > 0 else { throw .invalidTempo }
        let countIn = countInBeats ?? Self.quartersInFirstMeasure(selected)
        guard countIn >= 0 else { throw .invalidCountIn }
        self.events = selected
        self.section = section
        self.markedBpm = markedBpm
        self.tempoPercent = min(max(tempoPercent, Self.tempoPercentRange.lowerBound), Self.tempoPercentRange.upperBound)
        self.countInBeats = countIn
        bpm = markedBpm * Double(self.tempoPercent) / 100
        beatMs = 60_000 / bpm
        due = selected.map { [beatMs] event in (Double(countIn) + event.quarter - first.quarter) * beatMs }
        grades = Array(repeating: nil, count: selected.count)
        needed = selected.map { Set($0.pitches) }
        wrongPerEvent = Array(repeating: 0, count: selected.count)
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
        guard let since = runningSince else { return songMs }
        return songMs + Double(max(0, time - since))
    }

    public mutating func start(atMs time: Int64) {
        guard !isStarted else { return }
        isStarted = true
        runningSince = time
    }

    public mutating func pause(atMs time: Int64) {
        guard isStarted, !isPaused, !isFinished else { return }
        songMs = songTime(atMs: time)
        runningSince = nil
        isPaused = true
    }

    public mutating func resume(atMs time: Int64) {
        guard isPaused, !isFinished else { return }
        isPaused = false
        runningSince = time
    }

    /// Grades events whose window has closed by `time` as missed (R6.6). Returns the newly missed indices.
    @discardableResult
    public mutating func update(atMs time: Int64) -> [Int] {
        guard isStarted, !isFinished else { return [] }
        return closeWindows(songTime(atMs: time))
    }

    /// Grades one played note (note-on with velocity > 0). Releases are ignored in tempo mode.
    public mutating func play(pitch: UInt8, atMs time: Int64) -> Result {
        guard isStarted, !isPaused, !isFinished else { return .ignored }
        let now = songTime(atMs: time)
        closeWindows(now)
        guard !isFinished else { return .ignored }
        let open = due.indices.filter { abs(now - due[$0]) <= Self.acceptMs }
        if let i = open.first(where: { grades[$0] == nil && needed[$0].contains(pitch) }) {
            needed[i].remove(pitch)
            guard needed[i].isEmpty else { return .match }
            let offset = now - due[i]
            let grade: Grade =
                abs(offset) <= Self.onTimeMs ? .onTime : (offset < 0 ? .early : .late)
            record(grade, event: i, offset: offset, at: now)
            return Result(rawValue: grade.rawValue)!
        }
        if open.contains(where: { events[$0].pitches.contains(pitch) }) {
            return .ignored
        }
        recordWrongNote(pitch, at: now)
        return .wrong
    }

    /// Restarts from the beginning with the same setup.
    public mutating func restart() {
        self = try! TempoSession(
            events: events, section: section, markedBpm: markedBpm, tempoPercent: tempoPercent,
            countInBeats: countInBeats)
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
            runningSince = nil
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

    /// The quarters between the first measure's start and the next measure's, or 4 when unknown.
    static func quartersInFirstMeasure(_ events: [ExpectedEvent]) -> Int {
        guard let first = events.first,
            let next = events.first(where: { $0.measure != first.measure })
        else { return 4 }
        let length = (next.quarter - (next.beat - 1)) - (first.quarter - (first.beat - 1))
        let quarters = Int(length.rounded())
        return (1...12).contains(quarters) ? quarters : 4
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
