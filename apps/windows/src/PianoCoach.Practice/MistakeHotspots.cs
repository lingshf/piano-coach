namespace PianoCoach.Practice;

/// <summary>The wrong notes in one written measure (R10.1), as a session saves them (R10.2).</summary>
public sealed record MeasureMistakes(int Measure, int Count);

/// <summary>
/// Mistake hotspots and Practise these measures (R10): the 1–3 written measures with the most wrong notes, in one
/// session or summed over a piece's saved sessions, and the section that practises them with one measure of context.
/// </summary>
public static class MistakeHotspots
{
    /// <summary>How many hotspots are listed (R10.5).</summary>
    public const int Shown = 3;

    /// <summary>The longest section, in written measures of the hands, that covers every hotspot (R10.7).</summary>
    public const int MaxMeasures = 8;

    /// <summary>A session's counts as saved (R10.2): every measure with a wrong note, in ascending measure order.</summary>
    public static IReadOnlyList<MeasureMistakes> Of(IEnumerable<MeasureErrors> errors)
    {
        ArgumentNullException.ThrowIfNull(errors);
        return Total(errors.Select(e => new MeasureMistakes(e.Measure, e.Errors)));
    }

    /// <summary>The cumulative view (R10.3): the saved counts of every session on <paramref name="scoreId"/>, summed per measure.</summary>
    public static IReadOnlyList<MeasureMistakes> Cumulative(IEnumerable<HistoryEntry> history, string scoreId)
    {
        ArgumentNullException.ThrowIfNull(history);
        return Total(history.Where(e => e.ScoreId == scoreId).SelectMany(e => e.MeasureMistakes ?? []));
    }

    /// <summary>
    /// The hotspots (R10.4–5): measures of the piece with at least one mistake, most first, equal counts by the lower
    /// measure, at most <see cref="Shown"/>. <paramref name="pieceMeasures"/> are the measures of the piece's events
    /// with both hands; counts for any other measure are ignored.
    /// </summary>
    public static IReadOnlyList<MeasureMistakes> Hotspots(IEnumerable<MeasureMistakes> counts, IEnumerable<int> pieceMeasures)
    {
        ArgumentNullException.ThrowIfNull(pieceMeasures);
        var piece = pieceMeasures.ToHashSet();
        return [.. Total(counts).Where(m => piece.Contains(m.Measure))
            .OrderByDescending(m => m.Count).ThenBy(m => m.Measure).Take(Shown)];
    }

    /// <summary>
    /// R10.7: Practise these measures uses both hands instead when a hotspot measure has no expected event for the
    /// hands to practise (History counts come from all hands).
    /// </summary>
    public static bool NeedsBothHands(IReadOnlyList<MeasureMistakes> hotspots, IReadOnlyList<PracticeEvent> handEvents)
    {
        ArgumentNullException.ThrowIfNull(hotspots);
        ArgumentNullException.ThrowIfNull(handEvents);
        var m = handEvents.Select(e => e.Measure).ToHashSet();
        return hotspots.Any(h => !m.Contains(h.Measure));
    }

    /// <summary>
    /// The section of Practise these measures (R10.7) for the expected events of the hands to practise, or none when
    /// there are no hotspots or the section has no events.
    /// </summary>
    public static Section? Section(IReadOnlyList<MeasureMistakes> hotspots, IReadOnlyList<PracticeEvent> handEvents)
    {
        ArgumentNullException.ThrowIfNull(hotspots);
        ArgumentNullException.ThrowIfNull(handEvents);
        var m = handEvents.Select(e => e.Measure).Distinct().Order().ToList();
        if (hotspots.Count == 0 || m.Count == 0)
        {
            return null;
        }

        var (from, to) = Around(m, hotspots.Min(h => h.Measure), hotspots.Max(h => h.Measure));
        if (m.Count(x => x >= from && x <= to) > MaxMeasures)
        {
            (from, to) = Around(m, hotspots[0].Measure, hotspots[0].Measure);
        }

        var section = new Section(from, to);
        return section.Select(handEvents).Count > 0 ? section : null;
    }

    private static (int From, int To) Around(List<int> m, int lo, int hi)
    {
        var below = m.Where(x => x < lo).ToList();
        var above = m.Where(x => x > hi).ToList();
        return (below.Count > 0 ? below[^1] : m[0], above.Count > 0 ? above[0] : m[^1]);
    }

    private static IReadOnlyList<MeasureMistakes> Total(IEnumerable<MeasureMistakes> counts)
    {
        ArgumentNullException.ThrowIfNull(counts);
        return [.. counts.Where(c => c.Count > 0).GroupBy(c => c.Measure)
            .Select(g => new MeasureMistakes(g.Key, g.Sum(c => c.Count))).OrderBy(c => c.Measure)];
    }
}
