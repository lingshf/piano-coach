namespace PianoCoach.Practice;

/// <summary>One score in a profile's progress: its best stars and how often and when it was last practised.</summary>
public sealed record ScoreProgress(string ScoreId, string Title, int BestStars, int Sessions, DateTimeOffset LastPlayed);

/// <summary>A profile's practice at a glance for the parent area (W18), from its own history only.</summary>
public sealed record ProgressSummary(
    int Sessions,
    TimeSpan Total,
    TimeSpan Today,
    int DaysThisWeek,
    int Streak,
    int Stars,
    IReadOnlyList<ScoreProgress> Scores,
    IReadOnlyList<HistoryEntry> Recent);

public static class ProfileProgress
{
    public const int RecentCount = 10;

    /// <summary>
    /// Totals, today's time, this week's practice days, the streak, and per score the best stars (W16 rules), session
    /// count and last time played (most recent first, titled as last played); <see cref="ProgressSummary.Stars"/> adds
    /// up the best stars of every score. <see cref="ProgressSummary.Recent"/> holds the newest <see cref="RecentCount"/> sessions.
    /// </summary>
    public static ProgressSummary Summarize(IEnumerable<HistoryEntry> history, DateOnly today, TimeZoneInfo zone)
    {
        ArgumentNullException.ThrowIfNull(history);
        ArgumentNullException.ThrowIfNull(zone);
        var entries = PracticeHistory.NewestFirst(history).ToList();
        var scores = entries.GroupBy(e => e.ScoreId)
            .Select(g => new ScoreProgress(g.Key, g.First().ScoreTitle, g.Max(Practice.Stars.For), g.Count(), g.First().FinishedAt))
            .OrderByDescending(s => s.LastPlayed)
            .ThenBy(s => s.ScoreId, StringComparer.Ordinal)
            .ToList();
        return new ProgressSummary(
            entries.Count,
            TimeSpan.FromMilliseconds(entries.Sum(e => e.DurationMs)),
            PracticeDays.PractisedOn(entries, today, zone),
            PracticeDays.Week(entries, today, zone).Count(d => d),
            PracticeDays.Streak(entries, today, zone),
            scores.Sum(s => s.BestStars),
            scores,
            [.. entries.Take(RecentCount)]);
    }
}
