namespace PianoCoach.Practice;

/// <summary>
/// An expected event as Practice sees it (rule R1/R8 output, without drawing data). <paramref name="Quarter"/> is the
/// performance onset in quarter notes (tempo mode); <paramref name="Graces"/>, <paramref name="Ornaments"/> and
/// <paramref name="Arpeggio"/> are the R8.4 fields.
/// </summary>
public sealed record PracticeEvent(
    int Measure,
    double Beat,
    IReadOnlyList<int> Pitches,
    double Quarter = 0,
    int Occurrence = 1,
    IReadOnlyList<int>? Graces = null,
    IReadOnlyList<int>? Ornaments = null,
    bool Arpeggio = false)
{
    public IReadOnlyList<int> GraceNotes => Graces ?? [];

    public IReadOnlyList<int> OrnamentNotes => Ornaments ?? [];
}

/// <summary>Tempo-map entry (R8.7): <paramref name="Bpm"/> from performance quarter <paramref name="Quarter"/>.</summary>
public sealed record TempoPoint(double Quarter, double Bpm);

/// <summary>
/// Measures <see cref="From"/>–<see cref="To"/> (R4.1). When the score repeats measures, the section starts at the
/// <see cref="FromOccurrence"/>-th playing of <see cref="From"/> and follows performance order (R8.10).
/// </summary>
public sealed record Section(int From, int To, int FromOccurrence = 1)
{
    /// <summary>The section's events out of all expected events, in order; empty if it has none.</summary>
    public IReadOnlyList<PracticeEvent> Select(IReadOnlyList<PracticeEvent> events)
    {
        ArgumentNullException.ThrowIfNull(events);
        if (events.All(e => e.Occurrence == 1) && FromOccurrence == 1)
        {
            return [.. events.Where(e => e.Measure >= From && e.Measure <= To)];
        }

        var start = -1;
        for (var k = 0; k < events.Count && start < 0; k++)
        {
            if (events[k].Measure == From && events[k].Occurrence == FromOccurrence)
            {
                start = k;
            }
        }

        if (start < 0)
        {
            return [];
        }

        var end = -1;
        for (var k = start; k < events.Count; k++)
        {
            if (events[k].Measure == To)
            {
                end = k;
                while (end + 1 < events.Count && events[end + 1].Measure == To)
                {
                    end++;
                }

                break;
            }
        }

        return end < 0 ? [] : [.. events.Skip(start).Take(end - start + 1)];
    }
}

public enum GradeResult
{
    Ignored,
    Wrong,
    Match,
    EventCompleted,
    PassCompleted,
    GoalReached,
    PassLimitReached,
}

public sealed record WrongNote(int Pass, int Event, int Measure, double Beat, IReadOnlyList<int> Expected, int Played);

public sealed record PassSummary(int WrongNotes, bool Clean);

public sealed record MeasureErrors(int Measure, int Errors);

public sealed record PracticeReport(
    int TotalEvents,
    int CompletedEvents,
    int FirstTryEvents,
    double Accuracy,
    int WrongNoteCount,
    long ElapsedMs,
    int Streak,
    bool GoalReached,
    bool Finished,
    IReadOnlyList<PassSummary> Passes,
    IReadOnlyList<WrongNote> WrongNotes,
    IReadOnlyList<MeasureErrors> MeasureErrors);
