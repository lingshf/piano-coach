/// Wait-mode practice over a section (rules R3–R5, with grace and ornament notes from R8.8). The only place that judges played notes (D1).
///
/// A value type with no platform dependencies: callers pass monotonic timestamps in milliseconds.
public struct PracticeSession: Sendable {
    public static let defaultGoal = 3
    public static let passLimit = 100
    public static let maxWrongNoteRecords = 1000

    public enum Result: String, Sendable, Equatable {
        case match
        case wrong
        case ignored
        case eventCompleted
        case passCompleted
        case goalReached
        case passLimitReached
    }

    public enum SetupError: Error, Equatable {
        case noExpectedEvents
        case invalidGoal
    }

    public let events: [ExpectedEvent]
    public let section: Section?
    public let goal: Int

    public private(set) var currentIndex = 0
    public private(set) var matchedPitches: Set<UInt8> = []
    public private(set) var passNumber = 1
    public private(set) var streak = 0
    public private(set) var isPaused = false
    public private(set) var isFinished = false
    public private(set) var goalReached = false

    private var passes: [PassSummary] = []
    private var wrongNotes: [WrongNote] = []
    private var wrongNoteCount = 0
    private var wrongNotesThisPass = 0
    private var wrongNotesThisEvent = 0
    private var completedEvents = 0
    private var firstTryEvents = 0
    private var errorsByMeasure: [Int: Int] = [:]
    private var activeSince: Int64?
    private var accumulatedMs: Int64 = 0
    private var started = false
    /// Ornament main notes of the last completed event, whose neighbours stay ignored until a played
    /// note outside their range matches (R8.8).
    private var carry: Set<UInt8> = []

    /// - Parameters:
    ///   - events: All expected events of the score for the chosen hands, in order.
    ///   - section: Measures to practise; `nil` means the whole score.
    public init(events: [ExpectedEvent], section: Section? = nil, goal: Int = defaultGoal) throws(SetupError) {
        guard goal > 0 else { throw .invalidGoal }
        let selected = section.map { $0.select(events) } ?? events
        guard !selected.isEmpty else { throw .noExpectedEvents }
        self.init(selected: selected, section: section, goal: goal)
    }

    private init(selected: [ExpectedEvent], section: Section?, goal: Int) {
        events = selected
        self.section = section
        self.goal = goal
    }

    public var currentEvent: ExpectedEvent? {
        isFinished ? nil : events[currentIndex]
    }

    /// Grades one played note (note-on with velocity > 0). Releases are not graded in wait mode.
    public mutating func play(pitch: UInt8, atMs time: Int64) -> Result {
        if isFinished || isPaused {
            return .ignored
        }
        let result = grade(pitch, atMs: time)
        if result != .ignored, !started {
            started = true
            if !isFinished { activeSince = time }
        }
        return result
    }

    private mutating func grade(_ pitch: UInt8, atMs time: Int64) -> Result {
        let event = events[currentIndex]
        if event.pitches.contains(pitch) {
            guard !matchedPitches.contains(pitch) else { return .ignored }
            matchedPitches.insert(pitch)
            if !ExpectedEvent.nearOrnament(pitch, carry) { carry = [] }
            guard matchedPitches.count == event.pitches.count else { return .match }
            return completeEvent(atMs: time)
        }
        if event.graces.contains(pitch) || ExpectedEvent.nearOrnament(pitch, carry.union(event.ornaments)) {
            return .ignored
        }
        recordWrongNote(pitch, event: event)
        return .wrong
    }

    public mutating func pause(atMs time: Int64) {
        guard !isFinished, !isPaused else { return }
        stopClock(atMs: time)
        isPaused = true
    }

    public mutating func resume(atMs time: Int64) {
        guard isPaused, !isFinished else { return }
        isPaused = false
        if started {
            activeSince = time
        }
    }

    /// Clears all progress; keeps the expected events, section and goal.
    public mutating func restart() {
        self = PracticeSession(selected: events, section: section, goal: goal)
    }

    public func report(atMs time: Int64) -> PracticeReport {
        let running = activeSince.map { max(0, time - $0) } ?? 0
        return PracticeReport(
            totalEvents: events.count,
            completedEvents: completedEvents,
            firstTryEvents: firstTryEvents,
            wrongNoteCount: wrongNoteCount,
            elapsedMs: accumulatedMs + running,
            streak: streak,
            goalReached: goalReached,
            finished: isFinished,
            passes: passes,
            wrongNotes: wrongNotes,
            measureErrors: errorsByMeasure.keys.sorted().map {
                MeasureErrors(measure: $0, errors: errorsByMeasure[$0]!)
            }
        )
    }

    private mutating func recordWrongNote(_ pitch: UInt8, event: ExpectedEvent) {
        wrongNoteCount += 1
        wrongNotesThisPass += 1
        wrongNotesThisEvent += 1
        errorsByMeasure[event.measure, default: 0] += 1
        if wrongNotes.count < Self.maxWrongNoteRecords {
            wrongNotes.append(
                WrongNote(
                    pass: passNumber,
                    event: currentIndex,
                    measure: event.measure,
                    beat: event.beat,
                    expected: event.pitches,
                    played: pitch
                )
            )
        }
    }

    private mutating func completeEvent(atMs time: Int64) -> Result {
        completedEvents += 1
        if wrongNotesThisEvent == 0 {
            firstTryEvents += 1
        }
        wrongNotesThisEvent = 0
        matchedPitches.removeAll()
        if !events[currentIndex].ornaments.isEmpty {
            carry = Set(events[currentIndex].ornaments)
        }
        if currentIndex + 1 < events.count {
            currentIndex += 1
            return .eventCompleted
        }
        return completePass(atMs: time)
    }

    private mutating func completePass(atMs time: Int64) -> Result {
        let clean = wrongNotesThisPass == 0
        passes.append(PassSummary(wrongNotes: wrongNotesThisPass, clean: clean))
        streak = clean ? streak + 1 : 0
        wrongNotesThisPass = 0
        currentIndex = 0
        carry = []
        if streak >= goal {
            goalReached = true
            finish(atMs: time)
            return .goalReached
        }
        if passes.count >= Self.passLimit {
            finish(atMs: time)
            return .passLimitReached
        }
        passNumber += 1
        return .passCompleted
    }

    private mutating func finish(atMs time: Int64) {
        stopClock(atMs: time)
        isFinished = true
    }

    /// Starts the clock at `time` as if a note had been graded: a chunk step that follows another keeps the
    /// session's time running between them (R12.3).
    mutating func continueClock(atMs time: Int64) {
        guard !isFinished, !started else { return }
        started = true
        if !isPaused { activeSince = time }
    }

    /// Finishes before the goal: a chunked session's 100th pass on a step that has not reached its goal (R12.5).
    mutating func endAtPassLimit(atMs time: Int64) {
        guard !isFinished else { return }
        finish(atMs: time)
    }

    private mutating func stopClock(atMs time: Int64) {
        if let since = activeSince {
            accumulatedMs += max(0, time - since)
            activeSince = nil
        }
    }
}

public struct PracticeReport: Sendable, Equatable {
    public var totalEvents: Int
    public var completedEvents: Int
    public var firstTryEvents: Int
    public var wrongNoteCount: Int
    public var elapsedMs: Int64
    public var streak: Int
    public var goalReached: Bool
    public var finished: Bool
    public var passes: [PassSummary]
    public var wrongNotes: [WrongNote]
    public var measureErrors: [MeasureErrors]

    /// First-try events over completed events; 1 when nothing is completed yet.
    public var accuracy: Double {
        completedEvents == 0 ? 1 : Double(firstTryEvents) / Double(completedEvents)
    }
}

public struct PassSummary: Sendable, Equatable {
    public var wrongNotes: Int
    public var clean: Bool
}

public struct WrongNote: Sendable, Equatable {
    /// 1-based pass number.
    public var pass: Int
    /// Index of the expected event within the section.
    public var event: Int
    public var measure: Int
    public var beat: Double
    public var expected: [UInt8]
    public var played: UInt8
}

public struct MeasureErrors: Sendable, Equatable {
    public var measure: Int
    public var errors: Int
}

/// Saved as `{measure, count}`, the form of a history entry's `measureMistakes` (R10.2).
extension MeasureErrors: Codable {
    private enum CodingKeys: String, CodingKey {
        case measure
        case errors = "count"
    }
}
