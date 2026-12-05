/// What the next pass practises (docs/ux.md "Practice settings"): the hands, the section, wait or tempo mode
/// with its tempo, the metronome and the wait-mode goal. The piece detail's settings card edits it and the
/// practice screen starts its sessions from it; a change applies to the next pass.
///
/// The count-in is not a setting (R14): tempo mode always counts in one bar (`MetronomePlan`), and a stored
/// count-in choice from an older version is ignored when decoding.
public struct PracticeSettings: Sendable, Equatable, Codable {
    public enum Mode: String, Sendable, CaseIterable, Codable {
        /// Wait mode (R3–R5): the score waits for the right notes.
        case wait
        /// Tempo mode (R6): the score moves on at the chosen tempo.
        case tempo
    }

    /// The tempo presets on the settings card, in percent of the marked tempo.
    public static let tempoPresets = [50, 75, 90, 100]
    /// Clean passes in a row the wait-mode goal can ask for.
    public static let goalRange = 1...10

    public var hands: HandSelection
    /// The measures to practise; `nil` is the whole piece.
    public var section: Section?
    public var mode: Mode
    /// Tempo mode's tempo in percent of the marked tempo, within `TempoSession.tempoPercentRange`.
    public var tempoPercent: Int
    /// The metronome (R14): tempo mode clicks on every played quarter after its count-in, and wait mode
    /// counts in before its first pass and after a restart. Off by default.
    public var metronome: Bool
    /// Wait mode's goal: clean passes in a row, within `goalRange`.
    public var goal: Int
    /// Tempo mode builds the section up to the tempo in steps (R11); no effect in wait mode.
    public var tempoLadder: Bool
    /// Wait mode learns the section two played measures at a time (R12); no effect in tempo mode. Change it with
    /// `setChunks(_:)`, which keeps it apart from Hands in turn.
    public private(set) var chunks: Bool
    /// Wait mode learns the section with the right hand, then the left, then both (R13); no effect in tempo mode.
    /// Change it with `setHandsInTurn(_:)`, which keeps it apart from Practise in chunks.
    public private(set) var handsInTurn: Bool

    public init(
        hands: HandSelection = .both, section: Section? = nil, mode: Mode = .wait, tempoPercent: Int = 100,
        metronome: Bool = false, goal: Int = PracticeSession.defaultGoal, tempoLadder: Bool = false,
        chunks: Bool = false, handsInTurn: Bool = false
    ) {
        self.hands = hands
        self.section = section
        self.mode = mode
        self.tempoPercent = tempoPercent
        self.metronome = metronome
        self.goal = goal
        self.tempoLadder = tempoLadder
        // R12, R13: never on together; Hands in turn wins in settings that have both.
        self.chunks = chunks && !handsInTurn
        self.handsInTurn = handsInTurn
    }

    /// The tempo preset in use, or `nil` for a custom tempo.
    public var tempoPreset: Int? {
        Self.tempoPresets.contains(tempoPercent) ? tempoPercent : nil
    }

    /// The tempo ladder runs: it is on and the mode is tempo (R11).
    public var laddering: Bool { mode == .tempo && tempoLadder }

    /// Practise in chunks runs: it is on and the mode is wait (R12).
    public var chunking: Bool { mode == .wait && chunks }

    /// Hands in turn runs: it is on and the mode is wait (R13).
    public var inTurn: Bool { mode == .wait && handsInTurn }

    /// Turns Practise in chunks on or off. R12 and R13: it and Hands in turn are never on together, so turning it
    /// on turns Hands in turn off.
    public mutating func setChunks(_ on: Bool) {
        chunks = on
        if on {
            handsInTurn = false
        }
    }

    /// Turns Hands in turn on or off; turning it on turns Practise in chunks off (R12, R13). The hands choice is
    /// kept and applies again once it is off (R13.2).
    public mutating func setHandsInTurn(_ on: Bool) {
        handsInTurn = on
        if on {
            chunks = false
        }
    }

    /// The settings in a few words, e.g. "Right · 75 % · m. 5–12" (tempo mode), "Right · 75 % · Ladder" (tempo
    /// ladder), "Both · Wait" (wait mode, whole piece), "Both · Wait · Chunks" (in chunks) or "In turn · Wait"
    /// (hands in turn). The practice screen's summary chip shows the same text.
    public var summary: String {
        var parts = [inTurn ? "In turn" : Self.handsTitle(hands), mode == .tempo ? "\(tempoPercent) %" : "Wait"]
        if laddering {
            parts.append("Ladder")
        }
        if chunking {
            parts.append("Chunks")
        }
        if let section {
            parts.append(Self.measuresTitle(section))
        }
        return parts.joined(separator: " · ")
    }

    /// The settings made valid for a score with these written measures: the tempo and goal inside their
    /// ranges and the section's ends inside the score.
    public func validated(measures: ClosedRange<Int>) -> PracticeSettings {
        var settings = self
        settings.tempoPercent = Self.clamp(tempoPercent, to: TempoSession.tempoPercentRange)
        settings.goal = Self.clamp(goal, to: Self.goalRange)
        settings.section = section?.clamped(to: measures)
        return settings
    }

    static func handsTitle(_ hands: HandSelection) -> String {
        switch hands {
        case .both: "Both"
        case .right: "Right"
        case .left: "Left"
        }
    }

    /// "m. 5–12", "m. 5" for one measure, "m. 5 (time 2)–12" when it starts at a repeated pass (R8.10).
    static func measuresTitle(_ section: Section) -> String {
        let start = section.fromOccurrence > 1 ? "\(section.from) (time \(section.fromOccurrence))" : "\(section.from)"
        guard section.to != section.from || section.fromOccurrence > 1 else {
            return "m. \(start)"
        }
        return "m. \(start)–\(section.to)"
    }

    private static func clamp(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }
}

extension PracticeSettings {
    enum CodingKeys: String, CodingKey {
        case hands, section, mode, tempoPercent, metronome, goal, tempoLadder, chunks, handsInTurn
    }

    /// Settings stored before the tempo ladder (R11) have no `tempoLadder`, before chunks (R12) no `chunks` and
    /// before Hands in turn (R13) no `handsInTurn` and before R14 no `metronome`: they are off. Other unknown keys,
    /// such as an old count-in choice, are ignored.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            hands: try container.decode(HandSelection.self, forKey: .hands),
            section: try container.decodeIfPresent(Section.self, forKey: .section),
            mode: try container.decode(Mode.self, forKey: .mode),
            tempoPercent: try container.decode(Int.self, forKey: .tempoPercent),
            metronome: try container.decodeIfPresent(Bool.self, forKey: .metronome) ?? false,
            goal: try container.decode(Int.self, forKey: .goal),
            tempoLadder: try container.decodeIfPresent(Bool.self, forKey: .tempoLadder) ?? false,
            chunks: try container.decodeIfPresent(Bool.self, forKey: .chunks) ?? false,
            handsInTurn: try container.decodeIfPresent(Bool.self, forKey: .handsInTurn) ?? false)
    }
}

extension Section {
    /// The same section with both ends moved inside `measures`.
    public func clamped(to measures: ClosedRange<Int>) -> Section {
        let clamp = { (measure: Int) in Swift.min(measures.upperBound, Swift.max(measures.lowerBound, measure)) }
        return Section(from: clamp(from), to: clamp(to), fromOccurrence: fromOccurrence)
    }

    /// Moves the start to `measure`. Without repeats (`keepsOrder`) the end moves along so the section never
    /// runs backwards; with repeats it may end on an earlier written measure played later (R8.10). The start
    /// keeps its pass where the new measure is played that often (`timesPlayed`).
    public func movingStart(to measure: Int, keepsOrder: Bool, timesPlayed: (Int) -> Int) -> Section {
        Section(
            from: measure, to: keepsOrder ? Swift.max(measure, to) : to,
            fromOccurrence: Swift.min(fromOccurrence, Swift.max(1, timesPlayed(measure))))
    }

    /// Moves the end to `measure`; without repeats the start moves along so the section never runs backwards.
    public func movingEnd(to measure: Int, keepsOrder: Bool, timesPlayed: (Int) -> Int) -> Section {
        let start = keepsOrder ? Swift.min(measure, from) : from
        return Section(
            from: start, to: measure, fromOccurrence: Swift.min(fromOccurrence, Swift.max(1, timesPlayed(start))))
    }
}
