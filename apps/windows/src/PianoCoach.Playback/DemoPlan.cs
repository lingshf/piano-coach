using PianoCoach.Score;

namespace PianoCoach.Playback;

/// <summary><see cref="Measure"/> marks the start of a played measure (its drawn id in NoteIds); it sounds nothing.</summary>
public enum DemoActionKind { NoteOn, NoteOff, End, Measure }

public readonly record struct DemoAction(double AtMs, DemoActionKind Kind, int Pitch, IReadOnlyList<string> NoteIds);

/// <summary>
/// Demo playback plan: note-on/off actions in time order, scaled by a speed factor.
/// Pure logic; the app sends the actions to a synthesizer and highlights the ids. Never touches practice state.
/// </summary>
public sealed class DemoPlan
{
    private readonly List<DemoAction> _actions;
    private int _next;

    /// <param name="speed">1 = score tempo, 0.5 = half speed.</param>
    /// <param name="measures">Played measure starts for following, rests included (R8.11).</param>
    /// <param name="span">
    /// Listen (P2): only this part of the performance plays, in score milliseconds, e.g. the selected section's played
    /// measures. Notes and measures starting in it play from its start; a note held past its end is released there.
    /// </param>
    public DemoPlan(IEnumerable<PlaybackNote> notes, double speed = 1.0, Hands hands = Hands.Both, IEnumerable<MeasureMark>? measures = null,
        (double FromMs, double ToMs)? span = null)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(speed);
        var (from, to) = span ?? (0, double.PositiveInfinity);
        bool Inside(double ms) => ms >= from && ms < to;

        _actions = [];
        foreach (var n in notes.Where(n => Inside(n.OnMs) && hands switch { Hands.Right => n.Staff == 1, Hands.Left => n.Staff == 2, _ => true }))
        {
            _actions.Add(new((n.OnMs - from) / speed, DemoActionKind.NoteOn, n.Pitch, n.NoteIds));
            _actions.Add(new((Math.Min(n.OffMs, to) - from) / speed, DemoActionKind.NoteOff, n.Pitch, n.NoteIds));
        }
        var marks = measures?.Where(m => Inside(m.OnMs)).ToList() ?? [];
        // The demo lasts the whole played span (R8.11): trailing rest measures are followed and timed too.
        var end = Math.Max(_actions.Count == 0 ? 0 : _actions.Max(a => a.AtMs), marks.Count == 0 ? 0 : (Math.Min(marks.Max(m => m.EndMs), to) - from) / speed);
        foreach (var m in marks)
        {
            _actions.Add(new((m.OnMs - from) / speed, DemoActionKind.Measure, 0, [m.MeasureId]));
        }

        _actions.Add(new(end, DemoActionKind.End, 0, []));
        // At equal times: measure marks first, offs before ons so a repeated pitch is struck again; End last.
        _actions.Sort((a, b) => a.AtMs != b.AtMs ? a.AtMs.CompareTo(b.AtMs) : Rank(a.Kind).CompareTo(Rank(b.Kind)));
    }

    private static int Rank(DemoActionKind k) => k switch { DemoActionKind.Measure => -1, DemoActionKind.NoteOff => 0, DemoActionKind.NoteOn => 1, _ => 2 };

    public double DurationMs => _actions[^1].AtMs;
    public bool Done => _next >= _actions.Count;

    /// <summary>Returns the actions due at or before <paramref name="elapsedMs"/> that were not returned yet.</summary>
    public IReadOnlyList<DemoAction> Due(double elapsedMs)
    {
        var due = new List<DemoAction>();
        while (_next < _actions.Count && _actions[_next].AtMs <= elapsedMs)
        {
            due.Add(_actions[_next++]);
        }

        return due;
    }
}
