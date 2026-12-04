/// The report's "Most mistakes" and the section "Practise these measures" offers (R10,
/// docs/report-completion.md 3.2). It only reads the report; grading, stars and the saved report never change.
public struct ReportFocus: Sendable, Equatable {
    /// How many measures "Most mistakes" lists.
    public static let focusMeasureCount = 3
    /// The most played measures (measure, occurrence) the offered section may hold.
    public static let maxPlayedMeasures = 8

    /// The section to practise and its first and last event in the whole score's events for the same hands.
    public struct Range: Sendable, Equatable {
        public var section: Section
        public var firstEvent: Int
        public var lastEvent: Int

        public init(section: Section, firstEvent: Int, lastEvent: Int) {
            self.section = section
            self.firstEvent = firstEvent
            self.lastEvent = lastEvent
        }
    }

    /// The focus measures in rank order with their counts (R10 steps 1–2).
    public var mostMistakes: [MeasureErrors]
    /// The mistake range to offer, or `nil` when there is none (R10 steps 3–7).
    public var range: Range?

    /// The label of the offered range, e.g. "m. 5–7" or "m. 3 (time 2)".
    public var rangeTitle: String? {
        range.map { PracticeSettings.measuresTitle($0.section) }
    }

    /// - Parameters:
    ///   - scoreEvents: the whole score's expected events for the reported hands, in performance order.
    ///   - section: the practised section; `nil` is the whole score.
    ///   - measureErrors: every wrong note counted per written measure (R5, R6.8).
    ///   - wrongNoteEvents: the kept wrong-note records' `event`, indices in the practised section.
    public init(
        scoreEvents: [ExpectedEvent], section: Section?, measureErrors: [MeasureErrors], wrongNoteEvents: [Int]
    ) {
        let practised: ClosedRange<Int>?
        if let section {
            practised = section.bounds(in: scoreEvents)
        } else {
            practised = scoreEvents.isEmpty ? nil : 0...(scoreEvents.count - 1)
        }
        guard let practised else {
            mostMistakes = Array(Self.ranked(measureErrors, firstKept: [:], missing: 0).prefix(Self.focusMeasureCount))
            range = nil
            return
        }
        let events = Array(scoreEvents[practised])
        let kept = wrongNoteEvents.filter { events.indices.contains($0) }
        var firstKept: [Int: Int] = [:]
        for position in kept where firstKept[events[position].measure] == nil {
            firstKept[events[position].measure] = position
        }
        let focus = Array(
            Self.ranked(measureErrors, firstKept: firstKept, missing: events.count).prefix(Self.focusMeasureCount))
        mostMistakes = focus
        range = Self.range(
            scoreEvents: scoreEvents, practised: practised, focus: focus.map(\.measure), kept: kept,
            firstKept: firstKept)
    }

    public init(report: PracticeReport, scoreEvents: [ExpectedEvent], section: Section?) {
        self.init(
            scoreEvents: scoreEvents, section: section, measureErrors: report.measureErrors,
            wrongNoteEvents: report.wrongNotes.map(\.event))
    }

    public init(report: TempoReport, scoreEvents: [ExpectedEvent], section: Section?) {
        self.init(
            scoreEvents: scoreEvents, section: section, measureErrors: report.measureErrors,
            wrongNoteEvents: report.wrongNotes.map(\.event))
    }

    /// Most errors first; ties by the first kept position (none sorts last), then by lower measure number.
    private static func ranked(
        _ measureErrors: [MeasureErrors], firstKept: [Int: Int], missing: Int
    ) -> [MeasureErrors] {
        measureErrors.filter { $0.errors > 0 }.sorted {
            if $0.errors != $1.errors { return $0.errors > $1.errors }
            let first = firstKept[$0.measure] ?? missing
            let second = firstKept[$1.measure] ?? missing
            if first != second { return first < second }
            return $0.measure < $1.measure
        }
    }

    private static func range(
        scoreEvents: [ExpectedEvent], practised: ClosedRange<Int>, focus: [Int], kept: [Int], firstKept: [Int: Int]
    ) -> Range? {
        let offset = practised.lowerBound
        let events = Array(scoreEvents[practised])
        let positions = kept.filter { focus.contains(events[$0].measure) }
        guard let low = positions.min(), let high = positions.max() else { return nil }
        let candidate = { (first: Int, last: Int) -> Range? in
            Self.candidate(scoreEvents: scoreEvents, offset: offset, first: first, last: last)
        }
        var found = candidate(run(of: low, in: events).lowerBound, run(of: high, in: events).upperBound)
        if found == nil, let hotspot = focus.first(where: { firstKept[$0] != nil }) {
            var counts: [ClosedRange<Int>: Int] = [:]
            for position in kept where events[position].measure == hotspot {
                counts[run(of: position, in: events), default: 0] += 1
            }
            let most = counts.values.max() ?? 0
            if let best = counts.filter({ $0.value == most }).keys.min(by: { $0.lowerBound < $1.lowerBound }) {
                found = candidate(best.lowerBound, best.upperBound)
            }
        }
        guard let found, found.firstEvent != practised.lowerBound || found.lastEvent != practised.upperBound else {
            return nil
        }
        return found
    }

    /// The section from the run at `first` to the run at `last` (section indices), if R8.10 selects it as one
    /// continuous block of at most `maxPlayedMeasures` played measures.
    private static func candidate(scoreEvents: [ExpectedEvent], offset: Int, first: Int, last: Int) -> Range? {
        let start = scoreEvents[first + offset]
        let end = scoreEvents[last + offset]
        let section = Section(from: start.measure, to: end.measure, fromOccurrence: start.occurrence)
        guard let bounds = section.bounds(in: scoreEvents), bounds.lowerBound == first + offset,
            bounds.upperBound >= last + offset
        else { return nil }
        let played = Set(scoreEvents[bounds].map(PlayedMeasure.init))
        guard played.count <= maxPlayedMeasures else { return nil }
        return Range(section: section, firstEvent: bounds.lowerBound, lastEvent: bounds.upperBound)
    }

    /// The run (consecutive events with the same measure and occurrence) holding `index`.
    private static func run(of index: Int, in events: [ExpectedEvent]) -> ClosedRange<Int> {
        let key = PlayedMeasure(events[index])
        var first = index
        var last = index
        while first > 0, PlayedMeasure(events[first - 1]) == key {
            first -= 1
        }
        while last + 1 < events.count, PlayedMeasure(events[last + 1]) == key {
            last += 1
        }
        return first...last
    }

    /// A measure as played: its written number and which time it is played (R8.10).
    private struct PlayedMeasure: Hashable {
        var measure: Int
        var occurrence: Int

        init(_ event: ExpectedEvent) {
            measure = event.measure
            occurrence = event.occurrence
        }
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
    /// The settings for "Practise these measures": `section` and the reported `hands` (the range was found in
    /// their events); mode, tempo, metronome and goal stay as they are.
    public func practising(_ section: Section, hands: HandSelection) -> PracticeSettings {
        var settings = self
        settings.section = section
        settings.hands = hands
        return settings
    }
}
