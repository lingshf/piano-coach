/// One onset the player must play: the distinct pitches of the selected hands (rules R1 and R8.4).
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
    /// Which time this written measure is played in performance order (R8.4), from 1.
    public var occurrence: Int
    /// Grace notes before this onset: optional, never wrong (R8.5).
    public var graces: [UInt8]
    /// Main notes carrying a trill, mordent or turn: neighbours within 2 semitones are ignored (R8.6).
    public var ornaments: [UInt8]
    /// An arpeggiated chord, graded by its earliest note in tempo mode (R8.7).
    public var arpeggio: Bool

    public init(
        quarter: Double = 0,
        timeMs: Double = 0,
        measure: Int,
        beat: Double,
        pitches: [UInt8],
        noteIDs: [String] = [],
        occurrence: Int = 1,
        graces: [UInt8] = [],
        ornaments: [UInt8] = [],
        arpeggio: Bool = false
    ) {
        self.quarter = quarter
        self.timeMs = timeMs
        self.measure = measure
        self.beat = beat
        self.pitches = Array(Set(pitches)).sorted()
        self.noteIDs = noteIDs
        self.occurrence = occurrence
        self.graces = Array(Set(graces)).sorted()
        self.ornaments = Array(Set(ornaments)).sorted()
        self.arpeggio = arpeggio
    }

    /// Whether `pitch` is within the ornament range of one of `ornaments` (R8.6).
    static func nearOrnament(_ pitch: UInt8, _ ornaments: some Sequence<UInt8>) -> Bool {
        ornaments.contains { abs(Int(pitch) - Int($0)) <= ornamentRange }
    }

    static let ornamentRange = 2
}

/// A tempo change in performance order: from `quarter` on, `bpm` quarter notes per minute (R8.9).
public struct TempoPoint: Sendable, Equatable, Codable {
    public var quarter: Double
    public var bpm: Double

    public init(quarter: Double, bpm: Double) {
        self.quarter = quarter
        self.bpm = bpm
    }
}

extension [TempoPoint] {
    /// Milliseconds from quarter 0 to `quarter` at 100 %, following the map.
    public func milliseconds(atQuarter quarter: Double) -> Double {
        var ms = 0.0
        for (k, point) in enumerated() {
            let end = k + 1 < count ? self[k + 1].quarter : .infinity
            if quarter <= point.quarter { break }
            ms += (Swift.min(quarter, end) - point.quarter) * 60_000 / point.bpm
        }
        return ms
    }

    /// The tempo in force at `quarter`.
    public func bpm(atQuarter quarter: Double) -> Double {
        last { $0.quarter <= quarter }?.bpm ?? first?.bpm ?? TempoSession.defaultMarkedBpm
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

/// A continuous range of measures (inclusive). With repeats, it starts at a chosen pass of the `from`
/// measure and runs in performance order to the first following `to` measure (R8.10).
public struct Section: Sendable, Equatable, Codable {
    public var from: Int
    public var to: Int
    /// Which time the `from` measure is played; 1 = its first time.
    public var fromOccurrence: Int

    /// Keeps the direction given: in performance order a section may run from a later written measure to an
    /// earlier one that is played after it (R8.10).
    public init(from: Int, to: Int, fromOccurrence: Int = 1) {
        self.from = from
        self.to = to
        self.fromOccurrence = Swift.max(1, fromOccurrence)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let occurrence = try container.decodeIfPresent(Int.self, forKey: .fromOccurrence) ?? 1
        guard occurrence >= 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .fromOccurrence, in: container, debugDescription: "fromOccurrence must be at least 1")
        }
        let from = try container.decode(Int.self, forKey: .from)
        let to = try container.decode(Int.self, forKey: .to)
        if container.contains(.fromOccurrence) {
            self.init(from: from, to: to, fromOccurrence: occurrence)
        } else {
            // Written before R8: sections were always stored lowest measure first.
            self.init(from: min(from, to), to: max(from, to))
        }
    }

    /// Whether `measure` lies between the two ends, in either direction.
    public func contains(measure: Int) -> Bool {
        (min(from, to)...max(from, to)).contains(measure)
    }

    /// The section's events: without repeats, those in `from...to`; in performance order, from the first
    /// event of the `from` measure's chosen pass to the last event of the first `to` measure run at or
    /// after it. Empty when either end has no event.
    public func select(_ events: [ExpectedEvent]) -> [ExpectedEvent] {
        guard events.contains(where: { $0.occurrence != 1 }) || fromOccurrence != 1 else {
            return events.filter { contains(measure: $0.measure) }
        }
        guard let start = events.firstIndex(where: { $0.measure == from && $0.occurrence == fromOccurrence }),
            var end = events[start...].firstIndex(where: { $0.measure == to })
        else { return [] }
        while end + 1 < events.count, events[end + 1].measure == to { end += 1 }
        return Array(events[start...end])
    }
}
