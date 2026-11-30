import Foundation

/// What Home shows (docs/ux.md Navigation): the pieces practised most recently, the one to continue, and
/// today's practice time against the profile's daily goal (D11).
public enum HomeSummary {
    /// Score ids of the most recently practised pieces, newest first, each once, at most `limit`.
    /// Pieces that are no longer in the library (`isAvailable` false, e.g. a deleted import) are skipped,
    /// so the first id is the piece to continue.
    public static func recentScoreIds(
        _ entries: [HistoryEntry], limit: Int, isAvailable: (String) -> Bool = { _ in true }
    ) -> [String] {
        guard limit > 0 else {
            return []
        }
        var seen: Set<String> = []
        var ids: [String] = []
        for entry in PracticeHistory.newestFirst(entries) where !seen.contains(entry.scoreId) {
            seen.insert(entry.scoreId)
            guard isAvailable(entry.scoreId) else {
                continue
            }
            ids.append(entry.scoreId)
            if ids.count == limit {
                break
            }
        }
        return ids
    }

    /// Whole minutes of practice, rounded down.
    public static func minutes(_ practisedMs: Int64) -> Int {
        Int(max(0, practisedMs) / 60_000)
    }

    /// Today's progress towards the daily goal, from 0 to 1 (reached or passed).
    public static func goalProgress(practisedMs: Int64, goalMinutes: Int) -> Double {
        guard goalMinutes > 0 else {
            return 1
        }
        return min(1, Double(max(0, practisedMs)) / Double(goalMinutes * 60_000))
    }
}
