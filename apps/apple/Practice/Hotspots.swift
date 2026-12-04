/// Mistake hotspots (R10): the measures where most wrong notes fall, and the section "Practise these measures"
/// builds from them. They only read wrong-note counts; grading, stars and saved reports never change.
public enum Hotspots {
    /// How many measures the list shows.
    public static let count = 3
    /// The longest section, in written measures with context, before falling back to the worst measure.
    public static let maxLength = 8

    /// The section to practise, the hands it uses, and its first and last event in the whole score's events for
    /// those hands.
    public struct Target: Sendable, Equatable {
        public var hands: HandSelection
        public var section: Section
        public var firstEvent: Int
        public var lastEvent: Int

        public init(hands: HandSelection, section: Section, firstEvent: Int, lastEvent: Int) {
            self.hands = hands
            self.section = section
            self.firstEvent = firstEvent
            self.lastEvent = lastEvent
        }
    }

    /// R10.3–5: sums the sessions' counts per written measure of the piece (`pieceMeasures`, both hands), then
    /// ranks by count, highest first, lower measure first on a tie, keeping the first three.
    public static func ranked(_ sessions: [[MeasureErrors]], pieceMeasures: Set<Int>) -> [MeasureErrors] {
        var total: [Int: Int] = [:]
        for session in sessions {
            for item in session where item.errors > 0 && pieceMeasures.contains(item.measure) {
                total[item.measure, default: 0] += item.errors
            }
        }
        return total.map { MeasureErrors(measure: $0.key, errors: $0.value) }
            .sorted { $0.errors != $1.errors ? $0.errors > $1.errors : $0.measure < $1.measure }
            .prefix(count).map { $0 }
    }

    /// R10.7: the section for `hotspots` (in rank order) with `hands`, switching to both hands when a hotspot has
    /// no event for them. `events(hands)` is the whole score's expected events for those hands. `nil` when there
    /// are no hotspots or no event is selected.
    public static func target(
        _ hotspots: [MeasureErrors], hands: HandSelection, events: (HandSelection) -> [ExpectedEvent]
    ) -> Target? {
        guard let worst = hotspots.first?.measure else { return nil }
        let numbers = hotspots.map(\.measure)
        var hands = hands
        var scoreEvents = events(hands)
        var measures = Set(scoreEvents.map(\.measure))
        if !numbers.allSatisfy(measures.contains), hands != .both {
            hands = .both
            scoreEvents = events(.both)
            measures = Set(scoreEvents.map(\.measure))
        }
        let sorted = measures.sorted()
        guard !sorted.isEmpty, let lo = numbers.min(), let hi = numbers.max() else { return nil }
        var span = Self.span(sorted, lo: lo, hi: hi)
        if span.length > maxLength {
            span = Self.span(sorted, lo: worst, hi: worst)
        }
        let section = Section(from: span.from, to: span.to, fromOccurrence: 1)
        guard let bounds = section.bounds(in: scoreEvents) else { return nil }
        return Target(hands: hands, section: section, firstEvent: bounds.lowerBound, lastEvent: bounds.upperBound)
    }

    /// One measure of `measures` (ascending) on each side of `lo`–`hi`, and the number of measures it spans.
    private static func span(_ measures: [Int], lo: Int, hi: Int) -> (from: Int, to: Int, length: Int) {
        let from = measures.last(where: { $0 < lo }) ?? measures[0]
        let to = measures.first(where: { $0 > hi }) ?? measures[measures.count - 1]
        return (from, to, measures.filter { $0 >= from && $0 <= to }.count)
    }
}
