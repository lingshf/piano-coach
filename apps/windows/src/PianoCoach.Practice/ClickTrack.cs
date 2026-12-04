namespace PianoCoach.Practice;

/// <summary>A measure as played (R8.5): its number, occurrence, start quarter in performance order and length in quarters.</summary>
public sealed record PlayedMeasure(int Measure, int Occurrence, double Quarter, double Length);

/// <summary>One click at song time <paramref name="TimeMs"/>; metronome clicks also name their measure and quarter (R14).</summary>
public sealed record Click(double TimeMs, bool Accent, int Measure = 0, int Occurrence = 0, double Quarter = 0);

/// <summary>The count-in and the metronome clicks of a section at a tempo (R14.2–R14.4).</summary>
public sealed record ClickPlan(int CountInBeats, double BeatMs, double FirstEventMs, IReadOnlyList<Click> CountIn, IReadOnlyList<Click> Clicks);

/// <summary>Count-in and metronome clicks (spec/matching-rules.md R14). Clicks are never graded.</summary>
public static class ClickTrack
{
    private const double Eps = 1e-6;

    /// <summary>
    /// R14.1: the played measures from the one holding the first event's quarter to the one holding the last event's
    /// quarter, in performance order.
    /// </summary>
    public static IReadOnlyList<PlayedMeasure> Played(IReadOnlyList<PracticeEvent> events, IReadOnlyList<PlayedMeasure> measures)
    {
        ArgumentNullException.ThrowIfNull(events);
        ArgumentNullException.ThrowIfNull(measures);
        if (events.Count == 0 || measures.Count == 0)
        {
            return [];
        }

        var ordered = measures.OrderBy(m => m.Quarter).ToList();
        var first = Holding(ordered, events[0].Quarter);
        var last = Holding(ordered, events[^1].Quarter);
        return first < 0 || last < first ? [] : ordered.GetRange(first, last - first + 1);
    }

    private static int Holding(List<PlayedMeasure> ordered, double quarter) =>
        ordered.FindLastIndex(m => m.Quarter <= quarter + Eps);

    /// <summary>
    /// R14.2: the first played measure's length in quarters, rounded up, or the next one's when the first is shorter (a
    /// pickup); at least 2.
    /// </summary>
    public static int CountInBeats(IReadOnlyList<PlayedMeasure> played)
    {
        ArgumentNullException.ThrowIfNull(played);
        if (played.Count == 0)
        {
            return 2;
        }

        var length = played.Count > 1 && played[0].Length < played[1].Length - Eps ? played[1].Length : played[0].Length;
        return Math.Max(2, (int)Math.Ceiling(length - Eps));
    }

    /// <summary>The tempo map used for timing: the score's when it is usable, else one tempo of <paramref name="markedBpm"/>.</summary>
    public static TempoPoint[] Map(IReadOnlyList<TempoPoint>? tempoMap, double markedBpm) =>
        tempoMap is { Count: > 0 } && tempoMap.All(t => t.Bpm > 0 && double.IsFinite(t.Bpm))
            ? [.. tempoMap.OrderBy(t => t.Quarter)]
            : [new TempoPoint(0, markedBpm > 0 ? markedBpm : TempoSession.DefaultMarkedBpm)];

    /// <summary>The score tempo at <paramref name="quarter"/>.</summary>
    public static double BpmAt(TempoPoint[] map, double quarter) => map.LastOrDefault(t => t.Quarter <= quarter)?.Bpm ?? map[0].Bpm;

    /// <summary>Milliseconds from quarter 0 to <paramref name="quarter"/> at 100 %, following the tempo map (R8.7).</summary>
    public static double MapMs(TempoPoint[] map, double quarter)
    {
        var ms = 0.0;
        for (var k = 0; k < map.Length; k++)
        {
            var start = map[k].Quarter;
            var end = k + 1 < map.Length ? map[k + 1].Quarter : double.PositiveInfinity;
            if (quarter <= start)
            {
                break;
            }

            ms += (Math.Min(quarter, end) - start) * 60000 / map[k].Bpm;
        }

        return ms;
    }

    /// <summary>
    /// R14.3–R14.4: the count-in (<c>countInBeats</c> quarter clicks at the section-start tempo, the first accented) and
    /// the metronome clicks on every played measure's quarters from the first event on, at their R8.9 song times.
    /// <paramref name="events"/> are the section's expected events.
    /// </summary>
    public static ClickPlan Plan(IReadOnlyList<PracticeEvent> events, IReadOnlyList<PlayedMeasure> measures, IReadOnlyList<TempoPoint>? tempoMap,
        double markedBpm, int tempoPercent)
    {
        ArgumentNullException.ThrowIfNull(events);
        if (events.Count == 0)
        {
            throw new ArgumentException("The section has no expected events.", nameof(events));
        }

        var map = Map(tempoMap, markedBpm);
        var p = tempoPercent / 100.0;
        var played = Played(events, measures);
        var beats = CountInBeats(played);
        var first = events[0].Quarter;
        var beatMs = 60000 / (BpmAt(map, first) * p);
        var firstMs = beats * beatMs;
        var countIn = Enumerable.Range(0, beats).Select(k => new Click(k * beatMs, k == 0)).ToList();
        var baseMs = MapMs(map, first);
        var clicks = new List<Click>();
        foreach (var m in played)
        {
            var n = (int)Math.Ceiling(m.Length - Eps);
            for (var k = 0; k < n; k++)
            {
                var q = m.Quarter + k;
                if (q < first - Eps)
                {
                    continue;
                }

                clicks.Add(new Click(firstMs + ((MapMs(map, q) - baseMs) / p), k == 0, m.Measure, m.Occurrence, q));
            }
        }

        return new ClickPlan(beats, beatMs, firstMs, countIn, clicks);
    }
}
