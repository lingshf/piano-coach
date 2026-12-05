/// The count-in and metronome clicks of one run (spec/matching-rules.md R14): how many quarters the count-in
/// lasts, when each click sounds in song time and which clicks are accented. Clicks are never graded.
///
/// A pure value: it reads the section's played measures (R8.5) and the tempo map (R8.9) and computes the
/// same `due` times as `TempoSession`, so the clicks follow every tempo change.
public struct MetronomePlan: Sendable, Equatable {
    /// A measure in performance order: its written number, which time it is played, where it starts in
    /// quarters and how long it is. Plain scores have one occurrence per measure.
    public struct Measure: Sendable, Equatable {
        public var measure: Int
        public var occurrence: Int
        public var quarter: Double
        public var length: Double

        public init(measure: Int, occurrence: Int = 1, quarter: Double, length: Double) {
            self.measure = measure
            self.occurrence = occurrence
            self.quarter = quarter
            self.length = length
        }
    }

    /// One click: its song time and whether it is the accented first beat.
    public struct Click: Sendable, Equatable {
        public var timeMs: Double
        public var accent: Bool

        public init(timeMs: Double, accent: Bool) {
            self.timeMs = timeMs
            self.accent = accent
        }
    }

    /// A metronome click on a quarter of a played measure (R14.4).
    public struct BeatClick: Sendable, Equatable {
        public var measure: Int
        public var occurrence: Int
        public var quarter: Double
        public var click: Click
    }

    /// The shortest count-in (R14.2).
    public static let minimumCountInBeats = 2

    /// Quarter clicks before the first event (R14.2).
    public let countInBeats: Int
    /// One quarter at the first event's tempo after applying the tempo percent.
    public let beatMs: Double
    /// Song time at which the first event is due: the end of the count-in.
    public let firstEventMs: Double
    /// The count-in clicks at `k × beatMs`, the first accented (R14.3).
    public let countIn: [Click]
    /// The metronome clicks on the played measures' quarters from the first event on (R14.4).
    public let clicks: [BeatClick]

    /// - Parameters:
    ///   - events: The run's expected events in order, already narrowed to the hands and section.
    ///   - measures: The score's measures in performance order (R8.5).
    ///   - tempoMap: The score's tempo changes at 100 %; must not be empty.
    ///   - tempoPercent: The run's tempo in percent of the marked tempo.
    /// - Returns: `nil` when there are no events, no measures or no valid tempo.
    public init?(events: [ExpectedEvent], measures: [Measure], tempoMap: [TempoPoint], tempoPercent: Int) {
        guard let first = events.first, let last = events.last, tempoPercent > 0,
            !tempoMap.isEmpty, tempoMap.allSatisfy({ $0.bpm.isFinite && $0.bpm > 0 }),
            let from = Self.index(containing: first.quarter, in: measures),
            let to = Self.index(containing: last.quarter, in: measures)
        else { return nil }
        let played = Array(measures[from...max(from, to)])
        let scale = Double(tempoPercent) / 100
        let beatMs = 60_000 / (tempoMap.bpm(atQuarter: first.quarter) * scale)
        let countInBeats = Self.countInBeats(played)
        let firstEventMs = Double(countInBeats) * beatMs
        let base = tempoMap.milliseconds(atQuarter: first.quarter)
        self.countInBeats = countInBeats
        self.beatMs = beatMs
        self.firstEventMs = firstEventMs
        countIn = (0..<countInBeats).map { Click(timeMs: Double($0) * beatMs, accent: $0 == 0) }
        clicks = played.flatMap { measure in
            (0..<Int(measure.length.rounded(.up))).compactMap { k -> BeatClick? in
                let quarter = measure.quarter + Double(k)
                guard quarter >= first.quarter else { return nil }
                let timeMs = firstEventMs + (tempoMap.milliseconds(atQuarter: quarter) - base) / scale
                return BeatClick(
                    measure: measure.measure, occurrence: measure.occurrence, quarter: quarter,
                    click: Click(timeMs: timeMs, accent: k == 0))
            }
        }
    }

    /// The clicks a run sounds, in time order: the count-in always, the measures' clicks with the metronome on.
    public func schedule(metronome: Bool) -> [Click] {
        metronome ? countIn + clicks.map(\.click) : countIn
    }

    /// R14.2: the first played measure's quarters rounded up, the next one's after a shorter pickup, at least 2.
    static func countInBeats(_ played: [Measure]) -> Int {
        guard let first = played.first else { return minimumCountInBeats }
        var length = first.length
        if played.count > 1, first.length < played[1].length {
            length = played[1].length
        }
        guard length.isFinite, length > 0 else { return minimumCountInBeats }
        return max(minimumCountInBeats, Int(min(length, 1_000).rounded(.up)))
    }

    /// The last measure starting at or before `quarter`: the one containing it.
    private static func index(containing quarter: Double, in measures: [Measure]) -> Int? {
        measures.lastIndex { $0.quarter <= quarter }
    }
}
