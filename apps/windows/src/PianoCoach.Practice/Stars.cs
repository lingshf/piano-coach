namespace PianoCoach.Practice;

/// <summary>
/// Stars for a finished practice of the whole score or a section (W16, same on every platform): accuracy of at least
/// 60% is 1 star, 80% is 2 and 95% is 3. Accuracy is the existing practice accuracy (R4/R6).
/// </summary>
public static class Stars
{
    public const int Max = 3;

    public static int For(double accuracy)
    {
        // Only floating-point noise (19 of 20 is 0.95 give or take 1e-16) counts as reaching a threshold; 94.999% does not.
        const double Noise = 1e-9;
        return accuracy >= 0.95 - Noise ? 3 : accuracy >= 0.8 - Noise ? 2 : accuracy >= 0.6 - Noise ? 1 : 0;
    }

    /// <summary>A saved session earns stars once at least one pass was played through.</summary>
    public static int For(HistoryEntry entry) => entry.Passes >= 1 ? For(entry.Accuracy) : 0;

    /// <summary>The best stars a profile's history holds for a score (0 if it was never finished).</summary>
    public static int Best(IEnumerable<HistoryEntry> history, string scoreId) =>
        history.Where(e => e.ScoreId == scoreId).Select(For).DefaultIfEmpty(0).Max();

    /// <summary>"★★☆" for 2 of 3.</summary>
    public static string Text(int stars) => new string('★', stars) + new string('☆', Max - stars);
}

/// <summary>Days practised, for the daily goal, the streak and the week's stickers (W16); days are local calendar days.</summary>
public static class PracticeDays
{
    public static DateOnly DayOf(HistoryEntry entry, TimeZoneInfo zone) =>
        DateOnly.FromDateTime(TimeZoneInfo.ConvertTime(entry.FinishedAt, zone).DateTime);

    public static TimeSpan PractisedOn(IEnumerable<HistoryEntry> history, DateOnly day, TimeZoneInfo zone) =>
        TimeSpan.FromMilliseconds(history.Where(e => DayOf(e, zone) == day).Sum(e => e.DurationMs));

    /// <summary>Days in a row with practice, up to today; a streak that ended yesterday still counts until today is over.</summary>
    public static int Streak(IEnumerable<HistoryEntry> history, DateOnly today, TimeZoneInfo zone)
    {
        var days = history.Select(e => DayOf(e, zone)).ToHashSet();
        var day = days.Contains(today) ? today : today.AddDays(-1);
        var streak = 0;
        while (days.Contains(day))
        {
            streak++;
            day = day.AddDays(-1);
        }

        return streak;
    }

    /// <summary>Monday to Sunday of the week of <paramref name="today"/>: whether there was practice that day.</summary>
    public static IReadOnlyList<bool> Week(IEnumerable<HistoryEntry> history, DateOnly today, TimeZoneInfo zone)
    {
        var monday = today.AddDays(-(((int)today.DayOfWeek + 6) % 7));
        var days = history.Select(e => DayOf(e, zone)).ToHashSet();
        return [.. Enumerable.Range(0, 7).Select(i => days.Contains(monday.AddDays(i)))];
    }
}
