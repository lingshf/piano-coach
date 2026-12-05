/// The practice screen's progress text (docs/ux.md "Practice screen"): one short line in the bottom transport
/// built from what the engine exposes, e.g. "Pass 2 · Clean 1/3 · m. 8".
public enum PracticeProgress {
    /// Wait mode: the pass, the clean passes in a row towards the goal and the current measure.
    public static func wait(pass: Int, streak: Int, goal: Int, measure: Int?) -> String {
        join(["Pass \(pass)", "Clean \(streak)/\(goal)"], measure: measure)
    }

    /// Tempo mode: the tempo in beats per minute and the current measure, e.g. "♩=60 · m. 3".
    public static func tempo(bpm: Double, measure: Int?) -> String {
        join(["♩=\(Int(bpm.rounded()))"], measure: measure)
    }

    /// The tempo ladder (R11.6): the pass, the step's tempo percent and the step, quietly, e.g. "Pass 4 · 68 % ·
    /// step 4 of 5". It leaves out the measure so the step still fits the transport on a phone.
    public static func ladder(_ session: LadderSession) -> String {
        session.progress
    }

    /// Practise in chunks (R12.7): the step, its measures and the pass on it, quietly, e.g. "Chunk 3 of 7 · m. 1–4 ·
    /// Pass 2". The step's measures stand in for the current measure.
    public static func chunks(_ session: ChunkSession) -> String {
        session.progressText
    }

    /// Hands in turn (R13.6): the stage and the pass on it, quietly, e.g. "Right hand · 1 of 3 · Pass 2".
    public static func handsInTurn(_ session: HandsSession) -> String {
        session.progressText
    }

    /// The demo and the measure it is playing, e.g. "Demo · m. 8".
    public static func demo(measure: Int?) -> String {
        join(["Demo"], measure: measure)
    }

    private static func join(_ parts: [String], measure: Int?) -> String {
        (parts + (measure.map { ["m. \($0)"] } ?? [])).joined(separator: " · ")
    }
}

/// The practice screen's hardware keyboard shortcuts (docs/ux.md "Practice screen"). None takes a modifier,
/// so they only apply where nothing takes text input.
public enum PracticeShortcut: String, Sendable, CaseIterable {
    case playPause
    case restart
    case demo
    case hands
    case previousSection
    case nextSection
    case back

    /// The key: Space, R, D, H, [, ] and Esc.
    public var key: Character {
        switch self {
        case .playPause: " "
        case .restart: "r"
        case .demo: "d"
        case .hands: "h"
        case .previousSection: "["
        case .nextSection: "]"
        case .back: "\u{1B}"
        }
    }

    /// The shortcut for a key, ignoring case.
    public static func action(forKey key: Character) -> PracticeShortcut? {
        let lowered = Character(key.lowercased())
        return allCases.first { $0.key == lowered }
    }
}

extension HandSelection {
    /// The hands shortcut's next choice: both, then right, then left, then both again.
    public var next: HandSelection {
        switch self {
        case .both: .right
        case .right: .left
        case .left: .both
        }
    }
}

extension Section {
    /// The neighbouring section of the same length, for the [ and ] shortcuts: `direction` -1 is the one
    /// before, 1 the one after. It stops at the ends of `measures`, keeping its length where the score allows,
    /// and starts at the first time through its first measure.
    public func shifted(by direction: Int, within measures: ClosedRange<Int>) -> Section {
        let length = Swift.max(0, to - from)
        let span = Swift.min(length, measures.upperBound - measures.lowerBound)
        let step = direction.signum() * (length + 1)
        let start = Swift.min(measures.upperBound - span, Swift.max(measures.lowerBound, from + step))
        return Section(from: start, to: start + span)
    }
}

extension PracticeSettings {
    /// The settings with the hands moved on to the next choice (the H shortcut).
    public func cyclingHands() -> PracticeSettings {
        var settings = self
        settings.hands = hands.next
        return settings
    }

    /// The settings with the section moved by one section length (the [ and ] shortcuts). The whole piece
    /// has no neighbour, so it stays.
    public func shiftingSection(by direction: Int, within measures: ClosedRange<Int>) -> PracticeSettings {
        var settings = self
        settings.section = section?.shifted(by: direction, within: measures)
        return settings
    }
}
