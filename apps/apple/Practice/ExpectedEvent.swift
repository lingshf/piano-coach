/// One onset the player must play: the distinct pitches of the selected hands (rule R1).
public struct ExpectedEvent: Sendable, Equatable {
    /// Onset in quarter notes from the start of the score.
    public var quarter: Double
    /// Onset in milliseconds at the score's written tempo.
    public var timeMs: Double
    /// Measure number as written (MEI `measure@n`).
    public var measure: Int
    /// Position in the measure, in quarter notes counted from 1.
    public var beat: Double
    /// Distinct MIDI pitches, ascending.
    public var pitches: [UInt8]
    /// Engraved note ids, for highlighting.
    public var noteIDs: [String]

    public init(
        quarter: Double = 0,
        timeMs: Double = 0,
        measure: Int,
        beat: Double,
        pitches: [UInt8],
        noteIDs: [String] = []
    ) {
        self.quarter = quarter
        self.timeMs = timeMs
        self.measure = measure
        self.beat = beat
        self.pitches = Array(Set(pitches)).sorted()
        self.noteIDs = noteIDs
    }
}

/// Which staves the player practises: right hand = staff 1, left hand = staff 2.
public enum HandSelection: String, Sendable, CaseIterable, Codable {
    case both
    case right
    case left

    public var staves: Set<Int> {
        switch self {
        case .both: [1, 2]
        case .right: [1]
        case .left: [2]
        }
    }
}

/// A continuous range of measures (inclusive).
public struct Section: Sendable, Equatable, Codable {
    public var from: Int
    public var to: Int

    public init(from: Int, to: Int) {
        self.from = min(from, to)
        self.to = max(from, to)
    }

    public func contains(measure: Int) -> Bool {
        (from...to).contains(measure)
    }
}
