/// A running tempo-ladder session (R11): the ladder and the reports of its finished passes. The app runs each pass
/// as a `TempoSession` at `percent` and hands its finished report here; a run in progress is never part of it.
public struct LadderSession: Sendable, Equatable {
    public private(set) var ladder: TempoLadder
    /// The finished passes' reports, in order.
    public private(set) var passes: [TempoReport] = []

    /// A session for the chosen tempo percent, starting on `startStep` (R11.5).
    public init(target: Int, startStep: Int = 1) {
        ladder = TempoLadder(target: target, startStep: startStep)
    }

    /// The tempo percent of the next pass.
    public var percent: Int { ladder.percent }

    /// Complete, or at the pass limit (R11.4).
    public var finished: Bool { ladder.finished }

    /// The pass the progress text shows: the one being played, or the last one once finished.
    public var currentPass: Int { finished ? ladder.passes : ladder.passes + 1 }

    /// The progress text's ladder part, e.g. "Pass 4 · 68 % · step 4 of 5" (R11.6).
    public var progress: String { "Pass \(currentPass) · \(ladder.progress)" }

    /// A pass is clean with no wrong note and no missed event; early and late do not count (R11.2).
    public static func isClean(_ report: TempoReport) -> Bool {
        report.wrongNoteCount == 0 && report.timing.missed == 0
    }

    /// Counts a finished pass and moves (R11.3).
    @discardableResult
    public mutating func finish(_ report: TempoReport) -> TempoLadder.Move {
        passes.append(report)
        return ladder.finishPass(clean: Self.isClean(report))
    }

    /// The finished passes together, for the report, stars and hotspots (R11.7), or `nil` before the first one.
    public var report: TempoReport? { TempoReport.combining(passes) }

    /// The saved `ladder`, or `nil` before the first finished pass.
    public var record: TempoLadder.Record? { ladder.record }
}

extension TempoReport {
    /// Several finished passes as one report (R11.7): the counts, timing and `measureErrors` summed, the grades and
    /// wrong notes in pass order. Stars then use the sums of `firstTryEvents` and `totalEvents` (R9). `nil` when
    /// there is no pass.
    public static func combining(_ passes: [TempoReport]) -> TempoReport? {
        guard let first = passes.first else { return nil }
        guard passes.count > 1 else { return first }
        let sum = { (value: (TempoReport) -> Int) in passes.reduce(0) { $0 + value($1) } }
        let hits = passes.map { $0.timing.onTime + $0.timing.early + $0.timing.late }
        let hitCount = hits.reduce(0, +)
        let mean = { (value: (TimingStats) -> Double) -> Double in
            guard hitCount > 0 else { return 0 }
            return zip(passes, hits).reduce(0) { $0 + value($1.0.timing) * Double($1.1) } / Double(hitCount)
        }
        var errors: [Int: Int] = [:]
        for pass in passes {
            for item in pass.measureErrors {
                errors[item.measure, default: 0] += item.errors
            }
        }
        return TempoReport(
            totalEvents: sum(\.totalEvents),
            completedEvents: sum(\.completedEvents),
            firstTryEvents: sum(\.firstTryEvents),
            wrongNoteCount: sum(\.wrongNoteCount),
            elapsedMs: passes.reduce(0) { $0 + $1.elapsedMs },
            finished: passes.allSatisfy(\.finished),
            grades: passes.flatMap(\.grades),
            timing: TimingStats(
                onTime: sum(\.timing.onTime),
                early: sum(\.timing.early),
                late: sum(\.timing.late),
                missed: sum(\.timing.missed),
                meanOffsetMs: mean(\.meanOffsetMs),
                meanAbsOffsetMs: mean(\.meanAbsOffsetMs)
            ),
            wrongNotes: Array(passes.flatMap(\.wrongNotes).prefix(TempoSession.maxWrongNoteRecords)),
            measureErrors: errors.keys.sorted().map { MeasureErrors(measure: $0, errors: errors[$0]!) }
        )
    }
}
