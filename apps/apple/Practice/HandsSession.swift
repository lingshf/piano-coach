/// A wait-mode session practised with the hands in turn (R13). Each stage of the `HandsPlan` runs as a
/// `PracticeSession` of its own over that hand's events in the section's span (R13.1, R13.3), so grading stays in
/// `PracticeSession` (D1) and the hand not being practised is not played; this type moves from stage to stage with
/// `HandsProgress` and reports every pass of the session together (R13.7).
public struct HandsSession: Sendable {
    /// Each hand's whole-score expected events in performance order (R8.4).
    public let both: [ExpectedEvent]
    public let right: [ExpectedEvent]
    public let left: [ExpectedEvent]
    public let section: Section?
    /// Clean passes in a row with both hands, the last stage (R13.3).
    public let goal: Int
    public private(set) var progress: HandsProgress
    /// The current stage as a section of its own: its events are that hand's in the span only.
    public private(set) var stage: PracticeSession
    /// Reports of the stages already left, with the stage each belonged to.
    private var leftStages: [(report: PracticeReport, stage: HandsPlan.Stage)] = []

    /// - Parameters:
    ///   - both, right, left: All expected events of the score for each hands choice, in order.
    ///   - section: Measures to practise; `nil` means the whole score.
    public init(
        both: [ExpectedEvent], right: [ExpectedEvent], left: [ExpectedEvent], section: Section? = nil,
        goal: Int = PracticeSession.defaultGoal
    ) throws(PracticeSession.SetupError) {
        guard goal > 0 else { throw .invalidGoal }
        guard let plan = HandsPlan(both: both, right: right, left: left, section: section, goal: goal) else {
            throw .noExpectedEvents
        }
        self.both = both
        self.right = right
        self.left = left
        self.section = section
        self.goal = goal
        progress = HandsProgress(plan: plan)
        stage = Self.session(for: plan.stages[0], right: right, left: left, both: both)
    }

    private static func session(
        for stage: HandsPlan.Stage, right: [ExpectedEvent], left: [ExpectedEvent], both: [ExpectedEvent]
    ) -> PracticeSession {
        let events =
            switch stage.hands {
            case .right: right
            case .left: left
            case .both: both
            }
        // A stage is never empty and its goal is at least 1, so this cannot fail.
        return try! PracticeSession(events: Array(events[stage.range]), goal: stage.needed)
    }

    public var plan: HandsPlan { progress.plan }
    public var isFinished: Bool { progress.finished }
    /// The hands being practised now.
    public var hands: HandSelection { progress.stage.hands }

    /// Grades one played note on the current stage. A pass that ends counts towards the plan (R13.3–4): moving on
    /// reports `passCompleted` like any pass, with no banner or sound (R13.6); the session ends with `goalReached`
    /// or `passLimitReached`.
    public mutating func play(pitch: UInt8, atMs time: Int64) -> PracticeSession.Result {
        let result = stage.play(pitch: pitch, atMs: time)
        guard result == .passCompleted || result == .goalReached || result == .passLimitReached,
            let pass = stage.report(atMs: time).passes.last
        else { return result }
        let finished = progress.stage
        switch progress.finishPass(clean: pass.clean) {
        case .stay:
            return .passCompleted
        case .next:
            leftStages.append((stage.report(atMs: time), finished))
            stage = Self.session(for: progress.stage, right: right, left: left, both: both)
            stage.continueClock(atMs: time)
            return .passCompleted
        case .goalReached:
            return .goalReached
        case .passLimitReached:
            stage.endAtPassLimit(atMs: time)
            return .passLimitReached
        }
    }

    public mutating func pause(atMs time: Int64) {
        stage.pause(atMs: time)
    }

    public mutating func resume(atMs time: Int64) {
        stage.resume(atMs: time)
    }

    /// Clears all progress and returns to the first stage (R13.4); keeps the events, section and goal.
    public mutating func restart() {
        progress = HandsProgress(plan: progress.plan)
        stage = Self.session(for: progress.stage, right: right, left: left, both: both)
        leftStages = []
    }

    /// The progress text (R13.6), e.g. "Right hand · 1 of 3 · Pass 2": the pass on the current stage.
    public var progressText: String {
        "\(progress.title) · Pass \(stage.passNumber)"
    }

    /// Every pass of the session together (R13.7): `totalEvents` is the both-hands section's; the counts, passes,
    /// wrong notes and `measureErrors` are summed over all passes of all stages, with wrong notes numbered by
    /// session pass and by the both-hands section event at the same quarter.
    public func report(atMs time: Int64) -> PracticeReport {
        let bothStage = plan.stages[plan.stages.count - 1]
        let sectionEvents = Array(both[bothStage.range])
        let stages = leftStages + [(stage.report(atMs: time), progress.stage)]
        return PracticeReport.combining(
            stages.map { item in
                PracticeReport.Stage(
                    report: item.report,
                    sectionEvent: { self.sectionEvent($0, of: item.stage, in: sectionEvents) })
            },
            totalEvents: bothStage.events, streak: progress.streak, goalReached: progress.result == .goalReached,
            finished: progress.finished)
    }

    /// The both-hands section event of a stage's event: the first one at or after its quarter.
    private func sectionEvent(_ index: Int, of stage: HandsPlan.Stage, in sectionEvents: [ExpectedEvent]) -> Int {
        guard stage.hands != .both else { return index }
        let events = stage.hands == .right ? right : left
        let quarter = events[stage.firstEvent + index].quarter
        return sectionEvents.firstIndex { $0.quarter >= quarter } ?? sectionEvents.count - 1
    }

    /// The saved `handsInTurn` (R13.7).
    public var record: HandsProgress.Record { progress.record }
}
