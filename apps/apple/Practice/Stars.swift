import Foundation

/// Stars for one saved practice (R9, D11). They never change grading; the demo never earns them.
public enum Stars {
    public static let max = 3

    /// `firstTry` of `total` right first time, compared in whole numbers with no rounding (R9.3):
    /// at least 95 % is 3, 80 % is 2, 60 % is 1, else 0.
    public static func count(firstTry: Int, of total: Int) -> Int {
        guard total > 0, firstTry > 0 else { return 0 }
        let f = firstTry.multipliedReportingOverflow(by: 100)
        let at = { (percent: Int) -> Bool in
            let n = total.multipliedReportingOverflow(by: percent)
            // Counts never get this large; still never wrap.
            guard !f.overflow, !n.overflow else { return Double(firstTry) * 100 >= Double(total) * Double(percent) }
            return f.partialValue >= n.partialValue
        }
        return at(95) ? 3 : at(80) ? 2 : at(60) ? 1 : 0
    }

    /// Wait mode (R9.1, R9.2): after at least one completed pass, first-try over completed events.
    public static func wait(firstTryEvents: Int, completedEvents: Int, passes: Int) -> Int {
        passes >= 1 ? count(firstTry: firstTryEvents, of: completedEvents) : 0
    }

    /// Tempo mode (R9.1, R9.2): only a finished run, first-try over all events so missed ones count.
    public static func tempo(firstTryEvents: Int, totalEvents: Int, finished: Bool) -> Int {
        finished ? count(firstTry: firstTryEvents, of: totalEvents) : 0
    }

    public static func of(_ report: PracticeReport) -> Int {
        wait(
            firstTryEvents: report.firstTryEvents, completedEvents: report.completedEvents,
            passes: report.passes.count)
    }

    public static func of(_ report: TempoReport) -> Int {
        tempo(firstTryEvents: report.firstTryEvents, totalEvents: report.totalEvents, finished: report.finished)
    }

    /// The stars of a saved practice. Entries saved before stars existed have no first-try count; it
    /// is exactly `accuracy × completedEvents` (accuracy was that quotient), rounded back to a whole number.
    public static func of(_ entry: HistoryEntry) -> Int {
        let firstTry =
            entry.firstTryEvents
            ?? (entry.accuracy.isFinite
                ? Int(exactly: (entry.accuracy * Double(entry.completedEvents)).rounded()) : nil)
            ?? 0
        switch entry.mode {
        case .wait:
            return wait(firstTryEvents: firstTry, completedEvents: entry.completedEvents, passes: entry.passes ?? 0)
        case .tempo:
            // Only finished tempo runs are saved (R4.4).
            return tempo(firstTryEvents: firstTry, totalEvents: entry.totalEvents, finished: true)
        }
    }

    /// A profile's best for one score, with any hands, section or mode; 0 when it has none (R9.4).
    public static func best(in entries: [HistoryEntry], scoreId: String) -> Int {
        entries.lazy.filter { $0.scoreId == scoreId }.map(of).max() ?? 0
    }
}
