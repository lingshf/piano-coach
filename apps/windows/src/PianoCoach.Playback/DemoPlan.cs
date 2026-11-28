using PianoCoach.Score;

namespace PianoCoach.Playback;

public enum DemoActionKind { NoteOn, NoteOff, End }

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
    public DemoPlan(IEnumerable<PlaybackNote> notes, double speed = 1.0, Hands hands = Hands.Both)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(speed);

        _actions = [];
        foreach (var n in notes.Where(n => hands switch { Hands.Right => n.Staff == 1, Hands.Left => n.Staff == 2, _ => true }))
        {
            _actions.Add(new(n.OnMs / speed, DemoActionKind.NoteOn, n.Pitch, n.NoteIds));
            _actions.Add(new(n.OffMs / speed, DemoActionKind.NoteOff, n.Pitch, n.NoteIds));
        }
        var end = _actions.Count == 0 ? 0 : _actions.Max(a => a.AtMs);
        _actions.Add(new(end, DemoActionKind.End, 0, []));
        // At equal times: offs before ons so a repeated pitch is struck again; End last.
        _actions.Sort((a, b) => a.AtMs != b.AtMs ? a.AtMs.CompareTo(b.AtMs) : Rank(a.Kind).CompareTo(Rank(b.Kind)));
    }

    private static int Rank(DemoActionKind k) => k switch { DemoActionKind.NoteOff => 0, DemoActionKind.NoteOn => 1, _ => 2 };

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
