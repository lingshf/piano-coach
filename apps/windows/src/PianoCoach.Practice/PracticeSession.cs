namespace PianoCoach.Practice;

/// <summary>
/// Wait-mode practice over one section (spec/matching-rules.md R3–R5).
/// The single judge of right and wrong (D1). Not thread-safe; call from one thread.
/// </summary>
public sealed class PracticeSession
{
    public const int DefaultGoal = 3;
    public const int PassLimit = 100;
    public const int MaxWrongNoteRecords = 1000;

    private readonly HashSet<int> _matched = [];
    private readonly List<PassSummary> _passes = [];
    private readonly List<WrongNote> _wrongNotes = [];
    private readonly SortedDictionary<int, int> _measureErrors = [];

    private int _wrongInEvent;
    private int _wrongInPass;
    private int _completedEvents;
    private int _firstTryEvents;
    private int _wrongNoteCount;

    private bool _clockStarted;
    private long? _runningSince;
    private long _elapsedMs;

    /// <summary>A session over <paramref name="section"/> (the whole score if null); <paramref name="chunked"/> practises it in chunks (R12).</summary>
    public PracticeSession(IReadOnlyList<PracticeEvent> scoreEvents, Section? section = null, int goal = DefaultGoal, bool chunked = false)
    {
        ArgumentNullException.ThrowIfNull(scoreEvents);
        ArgumentOutOfRangeException.ThrowIfLessThan(goal, 1);

        Section = section;
        Goal = goal;
        Events = section is null ? [.. scoreEvents] : section.Select(scoreEvents);
        if (Events.Count == 0)
        {
            throw new ArgumentException("The section has no expected events.", nameof(section));
        }

        TotalEvents = Events.Count;
        if (chunked)
        {
            ChunkSteps = Chunks.Steps(Events);
            _stepPasses.Add((0, 0));
        }
    }

    private PracticeSession(IReadOnlyList<HandStage> stages, Section? section, int goal)
    {
        ArgumentOutOfRangeException.ThrowIfLessThan(goal, 1);
        Section = section;
        Goal = goal;
        HandStages = stages;
        Events = stages[0].Events;
        TotalEvents = stages[^1].Events.Count;
        _stepPasses.Add((0, 0));
    }

    /// <summary>A session that practises <paramref name="section"/> with the right hand, the left, then both (R13).</summary>
    public static PracticeSession InTurn(IReadOnlyList<PracticeEvent> both, IReadOnlyList<PracticeEvent> right, IReadOnlyList<PracticeEvent> left,
        Section? section = null, int goal = DefaultGoal) =>
        new(HandsInTurn.Stages(both, right, left, section), section, goal);

    /// <summary>Semitones around an ornament's main note that are ignored (R8.8).</summary>
    public const int OrnamentRange = 2;

    private readonly HashSet<int> _carry = [];

    private static bool NearOrnament(int pitch, IEnumerable<int> ornaments) => ornaments.Any(o => Math.Abs(pitch - o) <= OrnamentRange);

    /// <summary>The expected events being practised, in order: the section's, or the current hands-in-turn stage's.</summary>
    public IReadOnlyList<PracticeEvent> Events { get; private set; }

    /// <summary>The events the report counts: the section's, with both hands when practising hands in turn (R13.7).</summary>
    public int TotalEvents { get; }
    public Section? Section { get; }
    public int Goal { get; private set; }

    public int CurrentIndex { get; private set; }
    public PracticeEvent CurrentEvent => Events[CurrentIndex];
    public IReadOnlyCollection<int> MatchedPitches => _matched;
    public int Pass { get; private set; } = 1;
    public int Streak { get; private set; }
    public bool GoalReached { get; private set; }
    public bool Finished { get; private set; }
    public bool Paused { get; private set; }

    private readonly List<(int Passes, int Clean)> _stepPasses = [];
    private int _stepIndex;

    /// <summary>The steps of a chunked session (R12.3), or null when not practising in chunks.</summary>
    public IReadOnlyList<ChunkStep>? ChunkSteps { get; }

    /// <summary>The current step of a chunked session; null when not practising in chunks.</summary>
    public ChunkStep? Step => ChunkSteps?[_stepIndex];

    /// <summary>The stages of a hands-in-turn session (R13.1), or null when not practising hands in turn.</summary>
    public IReadOnlyList<HandStage>? HandStages { get; }

    /// <summary>The current stage of a hands-in-turn session; null when not practising hands in turn.</summary>
    public HandStage? Stage => HandStages?[_stepIndex];

    /// <summary>The pass number R12.7: the pass number within the current chunk step, from 1 when it starts; <see cref="Pass"/> when not in chunks.</summary>
    public int StepPass => ChunkSteps is not null ? _stepPasses[_stepIndex].Passes + (Finished ? 0 : 1) : Pass;

    private bool Stepped => ChunkSteps is not null || HandStages is not null;

    private int StepCount => ChunkSteps?.Count ?? HandStages?.Count ?? 1;

    /// <summary>The clean passes in a row the current pass range needs: R12.4 / R13.3 for a step or stage, else the goal.</summary>
    public int Needed => Chunks.Needed(_stepIndex + 1, StepCount, Goal);

    private int FirstIndex => Step?.FirstEvent ?? 0;
    private int LastIndex => Step?.LastEvent ?? Events.Count - 1;

    /// <summary>The current pass has graded input: a matched note or a wrong one.</summary>
    public bool PassStarted => !Finished && (CurrentIndex > FirstIndex || _matched.Count > 0 || _wrongInPass > 0);

    /// <summary>Grades one played note (note-on with velocity &gt; 0) at time <paramref name="timeMs"/>.</summary>
    public GradeResult Play(int pitch, long timeMs)
    {
        if (Finished || Paused)
        {
            return GradeResult.Ignored;
        }

        var result = Grade(pitch, timeMs);
        if (result != GradeResult.Ignored && !_clockStarted)
        {
            _clockStarted = true;
            _runningSince = timeMs;
            if (Finished)
            {
                StopClock(timeMs);
            }
        }

        return result;
    }

    private GradeResult Grade(int pitch, long timeMs)
    {
        var ev = CurrentEvent;
        if (!ev.Pitches.Contains(pitch))
        {
            if (ev.GraceNotes.Contains(pitch) || NearOrnament(pitch, ev.OrnamentNotes.Concat(_carry)))
            {
                return GradeResult.Ignored;
            }

            _wrongInEvent++;
            _wrongInPass++;
            _wrongNoteCount++;
            _measureErrors[ev.Measure] = _measureErrors.GetValueOrDefault(ev.Measure) + 1;
            if (_wrongNotes.Count < MaxWrongNoteRecords)
            {
                _wrongNotes.Add(new WrongNote(Pass, CurrentIndex, ev.Measure, ev.Beat, ev.Pitches, pitch));
            }

            return GradeResult.Wrong;
        }

        if (!_matched.Add(pitch))
        {
            return GradeResult.Ignored;
        }

        if (!NearOrnament(pitch, _carry))
        {
            _carry.Clear();
        }

        if (ev.Pitches.Any(p => !_matched.Contains(p)))
        {
            return GradeResult.Match;
        }

        _completedEvents++;
        if (_wrongInEvent == 0)
        {
            _firstTryEvents++;
        }

        _matched.Clear();
        _wrongInEvent = 0;
        if (ev.OrnamentNotes.Count > 0)
        {
            _carry.Clear();
            _carry.UnionWith(ev.OrnamentNotes);
        }

        if (CurrentIndex < LastIndex)
        {
            CurrentIndex++;
            return GradeResult.EventCompleted;
        }
        return EndPass(timeMs);
    }

    private GradeResult EndPass(long timeMs)
    {
        var clean = _wrongInPass == 0;
        _passes.Add(new PassSummary(_wrongInPass, clean));
        Streak = clean ? Streak + 1 : 0;
        _wrongInPass = 0;
        _carry.Clear();
        CurrentIndex = FirstIndex;
        if (Stepped)
        {
            var (passes, cleanPasses) = _stepPasses[_stepIndex];
            _stepPasses[_stepIndex] = (passes + 1, cleanPasses + (clean ? 1 : 0));
        }

        var last = _stepIndex == StepCount - 1;
        if (last && Streak >= Goal)
        {
            GoalReached = true;
            Finish(timeMs);
            return GradeResult.GoalReached;
        }
        if (Pass >= PassLimit)
        {
            Finish(timeMs);
            return GradeResult.PassLimitReached;
        }

        if (!last && Streak >= Needed)
        {
            // R12.4, R13.3: move on to the next step or stage; its streak starts again.
            _stepIndex++;
            _stepPasses.Add((0, 0));
            Streak = 0;
            if (HandStages is { } stages)
            {
                Events = stages[_stepIndex].Events;
            }
        }

        CurrentIndex = FirstIndex;
        Pass++;
        return GradeResult.PassCompleted;
    }

    private void Finish(long timeMs)
    {
        StopClock(timeMs);
        Finished = true;
    }

    public void Pause(long timeMs)
    {
        if (Finished || Paused)
        {
            return;
        }

        Paused = true;
        StopClock(timeMs);
    }

    public void Resume(long timeMs)
    {
        if (!Paused)
        {
            return;
        }

        Paused = false;
        if (_clockStarted && !Finished)
        {
            _runningSince = timeMs;
        }
    }

    /// <summary>Changes the clean-pass goal without losing progress; it is checked when the current pass ends.
    /// A chunked or hands-in-turn session keeps its goal (R12.6, R13.5: settings apply to the next start).</summary>
    public void SetGoal(int goal)
    {
        ArgumentOutOfRangeException.ThrowIfLessThan(goal, 1);
        if (Stepped)
        {
            throw new InvalidOperationException("A chunked or hands-in-turn session keeps its goal; a new goal applies to the next start (R12.6, R13.5).");
        }

        if (!Finished)
        {
            Goal = goal;
        }
    }

    /// <summary>Clears all progress; keeps events, section and goal (R5).</summary>
    public void Restart()
    {
        _matched.Clear();
        _carry.Clear();
        _passes.Clear();
        _wrongNotes.Clear();
        _measureErrors.Clear();
        _wrongInEvent = _wrongInPass = _completedEvents = _firstTryEvents = _wrongNoteCount = 0;
        _clockStarted = false;
        _runningSince = null;
        _elapsedMs = 0;
        _stepIndex = 0;
        _stepPasses.Clear();
        if (Stepped)
        {
            _stepPasses.Add((0, 0));
        }

        if (HandStages is { } stages)
        {
            Events = stages[0].Events;
        }

        CurrentIndex = 0;
        Pass = 1;
        Streak = 0;
        GoalReached = Finished = Paused = false;
    }

    public PracticeReport Report(long timeMs)
    {
        var elapsed = _elapsedMs + (_runningSince is { } since ? Math.Max(0, timeMs - since) : 0);
        var accuracy = _completedEvents == 0 ? 1.0 : (double)_firstTryEvents / _completedEvents;
        return new PracticeReport(
            TotalEvents, _completedEvents, _firstTryEvents, accuracy, _wrongNoteCount, elapsed,
            Streak, GoalReached, Finished,
            [.. _passes], [.. _wrongNotes],
            [.. _measureErrors.Select(kv => new MeasureErrors(kv.Key, kv.Value))]);
    }

    /// <summary>R12.8: the saved chunks, one entry per step reached; null when not practising in chunks.</summary>
    public ChunksRecord? ChunksRecord() => ChunkSteps is not { } steps ? null : new ChunksRecord(
        [.. _stepPasses.Select((s, k) => new ChunkStepRecord(k + 1, steps[k].From, steps[k].To, s.Passes, s.Clean))],
        GoalReached);

    /// <summary>R13.7: the saved stages, one entry per stage reached; null when not practising hands in turn.</summary>
    public HandsInTurnRecord? HandsRecord() => HandStages is not { } stages ? null : new HandsInTurnRecord(
        [.. _stepPasses.Select((s, k) => new HandStageRecord(k + 1, stages[k].Hands, s.Passes, s.Clean))],
        GoalReached);

    private void StopClock(long timeMs)
    {
        if (_runningSince is { } since)
        {
            _elapsedMs += Math.Max(0, timeMs - since);
        }

        _runningSince = null;
    }
}
