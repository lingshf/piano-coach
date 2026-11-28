namespace PianoCoach.Practice;

/// <summary>An expected event as Practice sees it (rule R1 output, without drawing data). <paramref name="Quarter"/> is the R1 onset in quarter notes (tempo mode).</summary>
public sealed record PracticeEvent(int Measure, double Beat, IReadOnlyList<int> Pitches, double Quarter = 0);

/// <summary>Measures <see cref="From"/>–<see cref="To"/>, inclusive (R4.1).</summary>
public sealed record Section(int From, int To);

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
