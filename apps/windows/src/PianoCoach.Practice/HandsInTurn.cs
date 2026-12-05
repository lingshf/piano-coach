namespace PianoCoach.Practice;

/// <summary>One stage of hands in turn (R13.1): <paramref name="Hands"/> is "right", "left" or "both"; the events are that hand's
/// whole-score events <paramref name="FirstEvent"/>…<paramref name="LastEvent"/>.</summary>
public sealed record HandStage(int Stage, string Hands, int FirstEvent, int LastEvent, IReadOnlyList<PracticeEvent> Events);

/// <summary>A stage reached in a saved hands-in-turn session (R13.7).</summary>
public sealed record HandStageRecord(int Stage, string Hands, int Passes, int CleanPasses);

/// <summary>The saved hands-in-turn part of a session (R13.7): one entry per stage reached; completed when the goal was reached with both hands.</summary>
public sealed record HandsInTurnRecord(IReadOnlyList<HandStageRecord> Stages, bool Completed);

/// <summary>Hands in turn (spec/matching-rules.md R13): right hand, left hand, then both.</summary>
public static class HandsInTurn
{
    public const string Right = "right";
    public const string Left = "left";
    public const string Both = "both";

    /// <summary>
    /// R13.1: the stages of <paramref name="section"/> (the whole score if null), selected with both hands. Each hand's stage is its
    /// events in the performance-quarter span of the both-hands section; when either hand has none there, only the both-hands stage.
    /// </summary>
    public static IReadOnlyList<HandStage> Stages(IReadOnlyList<PracticeEvent> both, IReadOnlyList<PracticeEvent> right,
        IReadOnlyList<PracticeEvent> left, Section? section)
    {
        ArgumentNullException.ThrowIfNull(both);
        ArgumentNullException.ThrowIfNull(right);
        ArgumentNullException.ThrowIfNull(left);
        var selected = section is null ? [.. both] : section.Select(both);
        if (selected.Count == 0)
        {
            throw new ArgumentException("The section has no expected events.", nameof(section));
        }

        var (from, to) = (selected[0].Quarter, selected[^1].Quarter);
        var first = IndexIn(both, selected[0]);
        var whole = new HandStage(0, Both, first, first + selected.Count - 1, selected);
        var r = Span(right, from, to, Right);
        var l = Span(left, from, to, Left);
        return r is null || l is null
            ? [whole with { Stage = 1 }]
            : [r with { Stage = 1 }, l with { Stage = 2 }, whole with { Stage = 3 }];
    }

    private static int IndexIn(IReadOnlyList<PracticeEvent> events, PracticeEvent ev)
    {
        for (var i = 0; i < events.Count; i++)
        {
            if (ReferenceEquals(events[i], ev) || events[i] == ev)
            {
                return i;
            }
        }

        return 0;
    }

    private static HandStage? Span(IReadOnlyList<PracticeEvent> events, double from, double to, string hands)
    {
        var first = -1;
        var last = -1;
        for (var i = 0; i < events.Count; i++)
        {
            if (events[i].Quarter >= from && events[i].Quarter <= to)
            {
                first = first < 0 ? i : first;
                last = i;
            }
        }

        return first < 0 ? null : new HandStage(0, hands, first, last, [.. events.Skip(first).Take(last - first + 1)]);
    }
}
