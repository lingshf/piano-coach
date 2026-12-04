/// "Most mistakes" and the section "Practise these measures" offers (R10): the report's latest view, or History's
/// cumulative view of a piece. It only reads wrong-note counts; grading, stars and saved reports never change.
public struct ReportFocus: Sendable, Equatable {
    /// The hotspots in rank order with their counts (R10.5).
    public var mostMistakes: [MeasureErrors]
    /// The section and hands to practise, or `nil` when there is none (R10.7).
    public var target: Hotspots.Target?

    /// The label of the offered section, e.g. "m. 4–6".
    public var rangeTitle: String? {
        target.map { PracticeSettings.measuresTitle($0.section) }
    }

    /// - Parameters:
    ///   - sessions: each session's wrong notes counted per written measure (R5, R6.8): one session for the latest
    ///     view, every saved session of the piece for the cumulative view (R10.3).
    ///   - hands: the reported session's hands, or the piece's current hands for the cumulative view (R10.7).
    ///   - events: the whole score's expected events for the given hands, in performance order.
    public init(
        sessions: [[MeasureErrors]], hands: HandSelection, events: (HandSelection) -> [ExpectedEvent]
    ) {
        let piece = Set(events(.both).map(\.measure))
        mostMistakes = Hotspots.ranked(sessions, pieceMeasures: piece)
        target = Hotspots.target(mostMistakes, hands: hands, events: events)
    }

    public init(
        measureErrors: [MeasureErrors], hands: HandSelection, events: (HandSelection) -> [ExpectedEvent]
    ) {
        self.init(sessions: [measureErrors], hands: hands, events: events)
    }

    public init(report: PracticeReport, hands: HandSelection, events: (HandSelection) -> [ExpectedEvent]) {
        self.init(measureErrors: report.measureErrors, hands: hands, events: events)
    }

    public init(report: TempoReport, hands: HandSelection, events: (HandSelection) -> [ExpectedEvent]) {
        self.init(measureErrors: report.measureErrors, hands: hands, events: events)
    }
}

extension Section {
    /// The whole-score indices `select(events)` returns, or `nil` when it is empty. A selection is always one
    /// continuous block of `events` (R4.1, R8.10).
    func bounds(in events: [ExpectedEvent]) -> ClosedRange<Int>? {
        guard events.contains(where: { $0.occurrence != 1 }) || fromOccurrence != 1 else {
            guard let first = events.firstIndex(where: { contains(measure: $0.measure) }),
                let last = events.lastIndex(where: { contains(measure: $0.measure) })
            else { return nil }
            return first...last
        }
        guard let start = events.firstIndex(where: { $0.measure == from && $0.occurrence == fromOccurrence }),
            var end = events[start...].firstIndex(where: { $0.measure == to })
        else { return nil }
        while end + 1 < events.count, events[end + 1].measure == to { end += 1 }
        return start...end
    }
}

extension PracticeSettings {
    /// The settings for "Practise these measures": `section` and the `hands` R10.7 chose; mode, tempo, metronome
    /// and goal stay as they are (R10.8).
    public func practising(_ section: Section, hands: HandSelection) -> PracticeSettings {
        var settings = self
        settings.section = section
        settings.hands = hands
        return settings
    }
}
