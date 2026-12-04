namespace PianoCoach.Practice;

/// <summary>What the ladder did after a pass (R11.3).</summary>
public enum LadderMove { Stay, Up, Down, Complete }

/// <summary>One visit to a ladder step (R11.7); <paramref name="Step"/> counts from 1.</summary>
public sealed record LadderStep(int Step, int Percent, int Passes, int CleanPasses);

/// <summary>The saved ladder of a tempo session (R11.7).</summary>
public sealed record LadderRecord(int Target, IReadOnlyList<LadderStep> Steps, int? Reached, bool Complete, int EndStep);

/// <summary>
/// The tempo ladder of one session (spec/matching-rules.md R11): five steps at 60–100 % of the target, moved by
/// consecutive clean or unclean passes. Each pass is one tempo-mode run (<see cref="TempoSession"/>) played by the caller.
/// </summary>
public sealed class TempoLadder
{
    public const int StepCount = 5;
    public const int MaxPasses = 100;
    private static readonly int[] Fractions = [60, 70, 80, 90, 100];

    private readonly List<LadderStep> _visits = [];
    private int _clean;
    private int _unclean;
    private int? _reachedStep;

    /// <param name="target">The chosen tempo percent (R6.1).</param>
    /// <param name="startStep">The step to start on (R11.5), from 1.</param>
    public TempoLadder(int target, int startStep = 1)
    {
        Target = target;
        Step = Math.Clamp(startStep, 1, StepCount);
    }

    public int Target { get; }

    /// <summary>The current step, from 1; after a move it is already the new one (R11.6).</summary>
    public int Step { get; private set; }

    public int Percent => PercentOf(Target, Step);

    public int Passes { get; private set; }

    public bool Complete { get; private set; }

    /// <summary>The ladder is complete or reached <see cref="MaxPasses"/> (R11.3–4).</summary>
    public bool Finished => Complete || Passes >= MaxPasses;

    /// <summary>R11.1: <c>(target × p + 50) div 100</c>, rounded half up; it may be below 50.</summary>
    public static int PercentOf(int target, int step) => ((target * Fractions[step - 1]) + 50) / 100;

    /// <summary>R11.2: a pass is clean with no wrong note and no missed event.</summary>
    public static bool IsClean(TempoReport report)
    {
        ArgumentNullException.ThrowIfNull(report);
        return IsClean(report.WrongNoteCount, report.Timing.Missed);
    }

    public static bool IsClean(int wrongNotes, int missed) => wrongNotes == 0 && missed == 0;

    /// <summary>Records a finished pass on the current step and moves (R11.3).</summary>
    public LadderMove Record(bool clean)
    {
        if (Finished)
        {
            throw new InvalidOperationException("The ladder has finished.");
        }

        Passes++;
        if (_visits.Count == 0 || _visits[^1].Step != Step || _moved)
        {
            _visits.Add(new LadderStep(Step, Percent, 0, 0));
            _moved = false;
        }

        var v = _visits[^1];
        _visits[^1] = v with { Passes = v.Passes + 1, CleanPasses = v.CleanPasses + (clean ? 1 : 0) };
        if (clean)
        {
            _clean++;
            _unclean = 0;
        }
        else
        {
            _unclean++;
            _clean = 0;
        }

        var move = _clean >= 2 ? Step == StepCount ? LadderMove.Complete : LadderMove.Up
            : _unclean >= 2 && Step > 1 ? LadderMove.Down
            : LadderMove.Stay;
        if (move is LadderMove.Up or LadderMove.Complete)
        {
            _reachedStep = Math.Max(_reachedStep ?? 0, Step);
        }

        switch (move)
        {
            case LadderMove.Complete:
                Complete = true;
                break;
            case LadderMove.Up:
                Step++;
                break;
            case LadderMove.Down:
                Step--;
                break;
        }

        if (move != LadderMove.Stay)
        {
            _clean = _unclean = 0;
            _moved = move != LadderMove.Complete;
        }

        return move;
    }

    private bool _moved;

    /// <summary>The saved ladder (R11.7), or null before the first pass finished.</summary>
    public LadderRecord? ToRecord() => Passes == 0 ? null
        : new LadderRecord(Target, [.. _visits], _reachedStep is { } r ? PercentOf(Target, r) : null, Complete, Step);
}
