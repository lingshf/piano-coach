/// The tempo ladder (R11): a tempo-mode session that builds a section up to the target tempo in five steps, two clean
/// passes up and two unclean passes down. It only counts passes; running them is the tempo session's job.
public struct TempoLadder: Equatable, Sendable {
    /// The steps' share of the target, in percent (R11.1).
    public static let stepPercents = [60, 70, 80, 90, 100]
    /// The session finishes after this many passes (R11.4).
    public static let passLimit = 100

    /// What happened after a pass (R11.3).
    public enum Move: String, Equatable, Sendable {
        case stay, up, down, complete
    }

    /// One visit to a step, in order (R11.7).
    public struct Visit: Codable, Equatable, Sendable {
        public var step: Int
        public var percent: Int
        public var passes: Int
        public var cleanPasses: Int

        public init(step: Int, percent: Int, passes: Int, cleanPasses: Int) {
            self.step = step
            self.percent = percent
            self.passes = passes
            self.cleanPasses = cleanPasses
        }
    }

    /// The saved `ladder` of a session (R11.7).
    public struct Record: Codable, Equatable, Sendable {
        public var target: Int
        public var steps: [Visit]
        /// The tempo percent of the highest step with two consecutive clean passes, if any.
        public var reached: Int?
        public var complete: Bool
        /// The step the next session starts on, from 1.
        public var endStep: Int

        public init(target: Int, steps: [Visit], reached: Int?, complete: Bool, endStep: Int) {
            self.target = target
            self.steps = steps
            self.reached = reached
            self.complete = complete
            self.endStep = endStep
        }

        /// "Reached 68 % of 75 %", or "Not yet reached the first step".
        public var summary: String {
            reached.map { "Reached \($0) % of \(target) %" } ?? "Not yet reached the first step"
        }
    }

    /// The tempo percent the player chose.
    public let target: Int
    /// The current step, from 1.
    public private(set) var step: Int
    /// Finished passes.
    public private(set) var passes = 0
    public private(set) var complete = false
    private var cleanStreak = 0
    private var uncleanStreak = 0
    private var visits: [Visit] = []
    private var newVisit = true
    private var reached: Int?

    /// A session starting on `startStep` (the latest ladder's `endStep`, R11.5), clamped to the steps.
    public init(target: Int, startStep: Int = 1) {
        self.target = target
        self.step = min(max(startStep, 1), Self.stepPercents.count)
    }

    /// Step `step`'s tempo percent: `(target × p + 50) div 100`, without R6.1's clamp.
    public static func percent(target: Int, step: Int) -> Int {
        (target * stepPercents[step - 1] + 50) / 100
    }

    /// The current step's tempo percent.
    public var percent: Int { Self.percent(target: target, step: step) }

    /// Complete, or at the pass limit.
    public var finished: Bool { complete || passes >= Self.passLimit }

    /// The progress text's step, e.g. "68 % · step 4 of 5" (R11.6).
    public var progress: String { "\(percent) % · step \(step) of \(Self.stepPercents.count)" }

    /// Counts a finished pass on the current step and moves (R11.3). A pass is clean with no wrong note and no
    /// missed event.
    @discardableResult
    public mutating func finishPass(clean: Bool) -> Move {
        precondition(!finished, "the ladder has finished")
        if newVisit {
            visits.append(Visit(step: step, percent: percent, passes: 0, cleanPasses: 0))
            newVisit = false
        }
        passes += 1
        visits[visits.count - 1].passes += 1
        if clean {
            visits[visits.count - 1].cleanPasses += 1
            cleanStreak += 1
            uncleanStreak = 0
        } else {
            uncleanStreak += 1
            cleanStreak = 0
        }
        let move: Move
        if cleanStreak >= 2 {
            reached = max(reached ?? 0, percent)
            if step == Self.stepPercents.count {
                complete = true
                move = .complete
            } else {
                step += 1
                move = .up
            }
        } else if uncleanStreak >= 2 && step > 1 {
            step -= 1
            move = .down
        } else {
            move = .stay
        }
        if move == .up || move == .down {
            cleanStreak = 0
            uncleanStreak = 0
            newVisit = true
        }
        return move
    }

    /// What is saved, or nil before the first finished pass (R11.7).
    public var record: Record? {
        passes == 0
            ? nil
            : Record(target: target, steps: visits, reached: reached, complete: complete, endStep: step)
    }
}
