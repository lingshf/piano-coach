/// A wait-mode session practised in chunks (R12). Each step of the `ChunkPlan` runs as a `PracticeSession` of its
/// own over the step's events (R12.3), so grading stays in `PracticeSession` (D1); this type moves from step to
/// step with `ChunkProgress` and reports every pass of the session together (R12.8).
public struct ChunkSession: Sendable {
    /// The section's events in performance order (R4.1, R8.10).
    public let events: [ExpectedEvent]
    public let section: Section?
    /// Clean passes in a row on the whole section, the last step (R12.4).
    public let goal: Int
    public private(set) var progress: ChunkProgress
    /// The current step as a section of its own: its events are those of the step only.
    public private(set) var step: PracticeSession
    /// Reports of the steps already left, each with its first event's index within the section.
    private var leftSteps: [(report: PracticeReport, firstEvent: Int)] = []

    /// - Parameters:
    ///   - events: All expected events of the score for the chosen hands, in order.
    ///   - section: Measures to practise; `nil` means the whole score.
    public init(
        events: [ExpectedEvent], section: Section? = nil, goal: Int = PracticeSession.defaultGoal
    ) throws(PracticeSession.SetupError) {
        guard goal > 0 else { throw .invalidGoal }
        let selected = section.map { $0.select(events) } ?? events
        guard !selected.isEmpty else { throw .noExpectedEvents }
        self.init(selected: selected, section: section, goal: goal)
    }

    private init(selected: [ExpectedEvent], section: Section?, goal: Int) {
        events = selected
        self.section = section
        self.goal = goal
        progress = ChunkProgress(plan: ChunkPlan(events: selected, goal: goal))
        step = Self.session(for: progress.step, in: selected)
    }

    private static func session(for step: ChunkPlan.Step, in events: [ExpectedEvent]) -> PracticeSession {
        // A step is never empty and its goal is at least 1, so this cannot fail.
        try! PracticeSession(events: Array(events[step.span.firstEvent...step.span.lastEvent]), goal: step.needed)
    }

    public var plan: ChunkPlan { progress.plan }
    public var isFinished: Bool { progress.finished }
    /// The current event's index within the section.
    public var currentIndex: Int { progress.step.span.firstEvent + step.currentIndex }

    /// Grades one played note on the current step. A pass that ends counts towards the plan (R12.4–5): moving on
    /// reports `passCompleted` like any pass, with no banner or sound (R12.7); the session ends with `goalReached`
    /// or `passLimitReached`.
    public mutating func play(pitch: UInt8, atMs time: Int64) -> PracticeSession.Result {
        let result = step.play(pitch: pitch, atMs: time)
        guard result == .passCompleted || result == .goalReached || result == .passLimitReached,
            let pass = step.report(atMs: time).passes.last
        else { return result }
        switch progress.finishPass(clean: pass.clean) {
        case .stay:
            return .passCompleted
        case .next:
            leftSteps.append((step.report(atMs: time), plan.steps[progress.stepIndex - 1].span.firstEvent))
            step = Self.session(for: progress.step, in: events)
            step.continueClock(atMs: time)
            return .passCompleted
        case .goalReached:
            return .goalReached
        case .passLimitReached:
            step.endAtPassLimit(atMs: time)
            return .passLimitReached
        }
    }

    public mutating func pause(atMs time: Int64) {
        step.pause(atMs: time)
    }

    public mutating func resume(atMs time: Int64) {
        step.resume(atMs: time)
    }

    /// Clears all progress and returns to step 1 (R12.5); keeps the events, section and goal.
    public mutating func restart() {
        self = ChunkSession(selected: events, section: section, goal: goal)
    }

    /// The progress text (R12.7), e.g. "Chunk 3 of 7 · m. 1–4 · Pass 2": the pass on the current step.
    public var progressText: String {
        "\(progress.title) · Pass \(step.passNumber)"
    }

    /// Every pass of the session together (R12.8): `totalEvents` is the section's; the counts, passes, wrong notes
    /// and `measureErrors` are summed over all passes of all steps, with wrong notes numbered by session pass and
    /// section event.
    public func report(atMs time: Int64) -> PracticeReport {
        let steps = leftSteps + [(step.report(atMs: time), progress.step.span.firstEvent)]
        let sum = { (value: (PracticeReport) -> Int) in steps.reduce(0) { $0 + value($1.report) } }
        var wrongNotes: [WrongNote] = []
        var passOffset = 0
        var errors: [Int: Int] = [:]
        for (report, firstEvent) in steps {
            for var note in report.wrongNotes {
                note.pass += passOffset
                note.event += firstEvent
                wrongNotes.append(note)
            }
            for item in report.measureErrors {
                errors[item.measure, default: 0] += item.errors
            }
            passOffset += report.passes.count
        }
        return PracticeReport(
            totalEvents: events.count,
            completedEvents: sum(\.completedEvents),
            firstTryEvents: sum(\.firstTryEvents),
            wrongNoteCount: sum(\.wrongNoteCount),
            elapsedMs: steps.reduce(0) { $0 + $1.report.elapsedMs },
            streak: progress.streak,
            goalReached: progress.result == .goalReached,
            finished: progress.finished,
            passes: steps.flatMap { $0.report.passes },
            wrongNotes: Array(wrongNotes.prefix(PracticeSession.maxWrongNoteRecords)),
            measureErrors: errors.keys.sorted().map { MeasureErrors(measure: $0, errors: errors[$0]!) }
        )
    }

    /// The saved `chunks` (R12.8).
    public var record: ChunkProgress.Record { progress.record }
}
