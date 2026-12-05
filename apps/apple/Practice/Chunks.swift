/// Practise in chunks (R12): a wait-mode section learnt two played measures at a time, joining the chunks as it
/// goes. `ChunkPlan` cuts the section into steps; `ChunkProgress` counts the passes and moves on.
public struct ChunkPlan: Equatable, Sendable {
    /// A contiguous run of the section's events, with the written measures of its first and last event.
    public struct Span: Equatable, Sendable {
        public var firstEvent: Int
        public var lastEvent: Int
        public var from: Int
        public var to: Int

        public init(firstEvent: Int, lastEvent: Int, from: Int, to: Int) {
            self.firstEvent = firstEvent
            self.lastEvent = lastEvent
            self.from = from
            self.to = to
        }

        /// "m. 1–4", or "m. 3" for one measure.
        public var title: String { from == to ? "m. \(from)" : "m. \(from)–\(to)" }
    }

    /// A step: chunks `firstChunk…lastChunk` (from 1) as one section, needing `needed` clean passes in a row.
    public struct Step: Equatable, Sendable {
        public var firstChunk: Int
        public var lastChunk: Int
        public var span: Span
        public var needed: Int
    }

    /// The played measures (R12.1), as event index ranges within the section.
    public let playedMeasures: [ClosedRange<Int>]
    public let chunks: [Span]
    public let steps: [Step]

    /// The plan for the section's events in performance order, with the session's goal.
    public init(events: [ExpectedEvent], goal: Int) {
        var played: [ClosedRange<Int>] = []
        for (index, event) in events.enumerated() {
            if let last = played.last, events[last.upperBound].measure == event.measure,
                events[last.upperBound].occurrence == event.occurrence
            {
                played[played.count - 1] = last.lowerBound...index
            } else {
                played.append(index...index)
            }
        }
        playedMeasures = played

        func span(_ first: Int, _ last: Int) -> Span {
            Span(firstEvent: first, lastEvent: last, from: events[first].measure, to: events[last].measure)
        }
        var groups: [ClosedRange<Int>] = []
        if played.count <= 3 {
            if let first = played.first, let last = played.last { groups = [first.lowerBound...last.upperBound] }
        } else {
            for start in stride(from: 0, to: played.count - 1, by: 2) {
                groups.append(played[start].lowerBound...played[start + 1].upperBound)
            }
            if played.count % 2 == 1, let last = groups.popLast() {
                groups.append(last.lowerBound...played[played.count - 1].upperBound)
            }
        }
        chunks = groups.map { span($0.lowerBound, $0.upperBound) }

        var steps: [Step] = []
        for k in chunks.indices {
            steps.append(Step(firstChunk: k + 1, lastChunk: k + 1, span: chunks[k], needed: 0))
            if k > 0 {
                steps.append(
                    Step(
                        firstChunk: 1, lastChunk: k + 1, span: span(chunks[0].firstEvent, chunks[k].lastEvent),
                        needed: 0))
            }
        }
        for i in steps.indices { steps[i].needed = i == steps.count - 1 ? goal : min(2, goal) }
        self.steps = steps
    }
}

/// The passes of a chunked session (R12.4–5, 8).
public struct ChunkProgress: Equatable, Sendable {
    /// What happened after a pass.
    public enum Move: String, Equatable, Sendable {
        case stay, next, goalReached, passLimitReached
    }

    /// One step reached, for the saved `chunks` record.
    public struct StepRecord: Codable, Equatable, Sendable {
        public var step: Int
        public var from: Int
        public var to: Int
        public var passes: Int
        public var cleanPasses: Int

        public init(step: Int, from: Int, to: Int, passes: Int, cleanPasses: Int) {
            self.step = step
            self.from = from
            self.to = to
            self.passes = passes
            self.cleanPasses = cleanPasses
        }
    }

    /// The saved `chunks` of a session.
    public struct Record: Codable, Equatable, Sendable {
        public var steps: [StepRecord]
        public var completed: Bool

        public init(steps: [StepRecord], completed: Bool) {
            self.steps = steps
            self.completed = completed
        }
    }

    public let plan: ChunkPlan
    public let passLimit: Int
    /// The current step's index in `plan.steps`.
    public private(set) var stepIndex = 0
    public private(set) var passes = 0
    /// Clean passes in a row on the current step.
    public private(set) var streak = 0
    /// Set by the pass that ended the session.
    public private(set) var result: Move?
    private var records: [StepRecord]

    public init(plan: ChunkPlan, passLimit: Int = PracticeSession.passLimit) {
        self.plan = plan
        self.passLimit = passLimit
        records = plan.steps.first.map { [Self.record(1, $0)] } ?? []
    }

    private static func record(_ number: Int, _ step: ChunkPlan.Step) -> StepRecord {
        StepRecord(step: number, from: step.span.from, to: step.span.to, passes: 0, cleanPasses: 0)
    }

    public var step: ChunkPlan.Step { plan.steps[stepIndex] }
    public var finished: Bool { result != nil }
    /// "Chunk 3 of 7 · m. 1–4", the step part of the progress text (R12.7).
    public var title: String { "Chunk \(stepIndex + 1) of \(plan.steps.count) · \(step.span.title)" }

    /// Counts a finished pass on the current step (R4.2's clean) and moves on.
    @discardableResult
    public mutating func finishPass(clean: Bool) -> Move {
        precondition(!finished, "the session has finished")
        passes += 1
        records[records.count - 1].passes += 1
        if clean {
            records[records.count - 1].cleanPasses += 1
            streak += 1
        } else {
            streak = 0
        }
        let last = stepIndex == plan.steps.count - 1
        let move: Move
        if last && streak >= step.needed {
            move = .goalReached
        } else if passes >= passLimit {
            move = .passLimitReached
        } else if streak >= step.needed {
            move = .next
        } else {
            move = .stay
        }
        switch move {
        case .next:
            stepIndex += 1
            streak = 0
            records.append(Self.record(stepIndex + 1, step))
        case .goalReached, .passLimitReached: result = move
        case .stay: break
        }
        return move
    }

    public var record: Record { Record(steps: records, completed: result == .goalReached) }
}
