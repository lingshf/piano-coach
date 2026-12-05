/// Hands in turn (R13): a wait-mode section learnt with the right hand, then the left, then both. `HandsPlan` finds
/// the stages; `HandsProgress` counts the passes and moves on.
public struct HandsPlan: Equatable, Sendable {
    /// One stage: a hand's events in the section's span, as indices into that hand's whole-score list.
    public struct Stage: Equatable, Sendable {
        public var hands: HandSelection
        public var firstEvent: Int
        public var lastEvent: Int
        public var needed: Int

        public init(hands: HandSelection, firstEvent: Int, lastEvent: Int, needed: Int) {
            self.hands = hands
            self.firstEvent = firstEvent
            self.lastEvent = lastEvent
            self.needed = needed
        }

        public var events: Int { lastEvent - firstEvent + 1 }
        public var range: ClosedRange<Int> { firstEvent...lastEvent }
    }

    public let stages: [Stage]

    /// The plan for the whole-score event lists of each hand (performance order), the section (nil for the whole
    /// score) and the session's goal. Nil when the section has no events.
    public init?(both: [ExpectedEvent], right: [ExpectedEvent], left: [ExpectedEvent], section: Section?, goal: Int) {
        let bounds = section.map { $0.bounds(in: both) } ?? (both.isEmpty ? nil : 0...(both.count - 1))
        guard let bounds else { return nil }
        let span = both[bounds.lowerBound].quarter...both[bounds.upperBound].quarter
        func inSpan(_ events: [ExpectedEvent]) -> ClosedRange<Int>? {
            guard let first = events.firstIndex(where: { span.contains($0.quarter) }),
                let last = events.lastIndex(where: { span.contains($0.quarter) })
            else { return nil }
            return first...last
        }
        var stages: [Stage] = []
        if let r = inSpan(right), let l = inSpan(left) {
            let needed = min(2, goal)
            stages.append(Stage(hands: .right, firstEvent: r.lowerBound, lastEvent: r.upperBound, needed: needed))
            stages.append(Stage(hands: .left, firstEvent: l.lowerBound, lastEvent: l.upperBound, needed: needed))
        }
        stages.append(Stage(hands: .both, firstEvent: bounds.lowerBound, lastEvent: bounds.upperBound, needed: goal))
        self.stages = stages
    }
}

/// The passes of a hands-in-turn session (R13.3–4, 7).
public struct HandsProgress: Equatable, Sendable {
    /// What happened after a pass.
    public enum Move: String, Equatable, Sendable {
        case stay, next, goalReached, passLimitReached
    }

    /// One stage reached, for the saved `handsInTurn` record.
    public struct StageRecord: Codable, Equatable, Sendable {
        public var stage: Int
        public var hands: HandSelection
        public var passes: Int
        public var cleanPasses: Int

        public init(stage: Int, hands: HandSelection, passes: Int, cleanPasses: Int) {
            self.stage = stage
            self.hands = hands
            self.passes = passes
            self.cleanPasses = cleanPasses
        }
    }

    /// The saved `handsInTurn` of a session.
    public struct Record: Codable, Equatable, Sendable {
        public var stages: [StageRecord]
        public var completed: Bool

        public init(stages: [StageRecord], completed: Bool) {
            self.stages = stages
            self.completed = completed
        }
    }

    public let plan: HandsPlan
    public let passLimit: Int
    /// The current stage's index in `plan.stages`.
    public private(set) var stageIndex = 0
    public private(set) var passes = 0
    /// Clean passes in a row on the current stage.
    public private(set) var streak = 0
    /// Set by the pass that ended the session.
    public private(set) var result: Move?
    private var records: [StageRecord]

    public init(plan: HandsPlan, passLimit: Int = PracticeSession.passLimit) {
        self.plan = plan
        self.passLimit = passLimit
        records = [StageRecord(stage: 1, hands: plan.stages[0].hands, passes: 0, cleanPasses: 0)]
    }

    public var stage: HandsPlan.Stage { plan.stages[stageIndex] }
    public var finished: Bool { result != nil }

    /// "Right hand · 1 of 3", the stage part of the progress text (R13.6).
    public var title: String {
        let name =
            switch stage.hands {
            case .right: "Right hand"
            case .left: "Left hand"
            case .both: "Both hands"
            }
        return "\(name) · \(stageIndex + 1) of \(plan.stages.count)"
    }

    /// Counts a finished pass on the current stage (R4.2's clean) and moves on.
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
        let last = stageIndex == plan.stages.count - 1
        let move: Move
        if last && streak >= stage.needed {
            move = .goalReached
        } else if passes >= passLimit {
            move = .passLimitReached
        } else if streak >= stage.needed {
            move = .next
        } else {
            move = .stay
        }
        switch move {
        case .next:
            stageIndex += 1
            streak = 0
            records.append(StageRecord(stage: stageIndex + 1, hands: stage.hands, passes: 0, cleanPasses: 0))
        case .goalReached, .passLimitReached: result = move
        case .stay: break
        }
        return move
    }

    public var record: Record { Record(stages: records, completed: result == .goalReached) }
}
