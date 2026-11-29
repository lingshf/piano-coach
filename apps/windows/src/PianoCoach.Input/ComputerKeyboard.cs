namespace PianoCoach.Input;

/// <summary>
/// The computer keyboard as a piano (W17), for learners without a MIDI piano. One octave and its sharps on the home
/// and top letter rows (A W S E D F T G Y H U J, and K for the next C); Z and X shift the octave down and up. Each key
/// sends MIDI 1.0 Note On (fixed velocity) and Note Off bytes, so its notes take the same input path as a piano's.
/// Holding a key does not repeat it, and a key releases the pitch it pressed even if the octave changed meanwhile.
/// Keys are upper-case letters (the Windows virtual-key codes of letters). Thread-safe.
/// </summary>
public sealed class ComputerKeyboard
{
    public const int Velocity = 80;
    public const int DefaultBase = 60;   // C4
    public const int LowestBase = 24;    // C1: the octave stays on an 88-key piano (A0–C8)
    public const int HighestBase = 96;   // C7: K is then C8
    public const char OctaveDown = 'Z';
    public const char OctaveUp = 'X';

    /// <summary>The note keys and their semitones above the octave's C.</summary>
    public static readonly IReadOnlyList<(char Key, int Offset)> NoteKeys =
    [
        ('A', 0), ('W', 1), ('S', 2), ('E', 3), ('D', 4), ('F', 5), ('T', 6),
        ('G', 7), ('Y', 8), ('H', 9), ('U', 10), ('J', 11), ('K', 12),
    ];

    private readonly object _lock = new();
    private readonly Action<byte[]> _send;
    private readonly Dictionary<char, int> _held = [];
    private int _base = DefaultBase;

    public ComputerKeyboard(Action<byte[]> send)
    {
        ArgumentNullException.ThrowIfNull(send);
        _send = send;
    }

    /// <summary>The octave changed; labels and description are new.</summary>
    public event Action? OctaveChanged;

    /// <summary>MIDI note of the A key (a C).</summary>
    public int Base
    {
        get
        {
            lock (_lock)
            {
                return _base;
            }
        }
    }

    /// <summary>Semitones above C of a note key, or null if <paramref name="key"/> is not one.</summary>
    public static int? OffsetOf(char key)
    {
        foreach (var (k, offset) in NoteKeys)
        {
            if (k == key)
            {
                return offset;
            }
        }

        return null;
    }

    /// <summary>Whether the keyboard uses <paramref name="key"/> (a note or octave key).</summary>
    public static bool Handles(char key) => key is OctaveDown or OctaveUp || OffsetOf(key) is not null;

    /// <summary>The letter of each pitch in the current octave, for labelling keys on screen.</summary>
    public IReadOnlyDictionary<int, char> Labels
    {
        get
        {
            var b = Base;
            return NoteKeys.ToDictionary(k => b + k.Offset, k => k.Key);
        }
    }

    /// <summary>The key map in words, e.g. "A W S E D F T G Y H U J K = C4–C5 · Z/X octave down/up".</summary>
    public string Describe()
    {
        var b = Base;
        return $"{string.Join(' ', NoteKeys.Select(k => k.Key))} = C{b / 12 - 1}–C{b / 12} · {OctaveDown}/{OctaveUp} octave down/up";
    }

    /// <summary>A key went down. Returns whether the keyboard uses the key (a held key's repeat is used and ignored).</summary>
    public bool KeyDown(char key)
    {
        byte[]? message = null;
        var octave = false;
        lock (_lock)
        {
            if (key is OctaveDown or OctaveUp)
            {
                var next = Math.Clamp(_base + (key == OctaveUp ? 12 : -12), LowestBase, HighestBase);
                octave = next != _base;
                _base = next;
            }
            else if (OffsetOf(key) is { } offset)
            {
                if (_held.TryAdd(key, _base + offset))
                {
                    message = [0x90, (byte)(_base + offset), Velocity];
                }
            }
            else
            {
                return false;
            }
        }

        if (message is not null)
        {
            _send(message);
        }

        if (octave)
        {
            OctaveChanged?.Invoke();
        }

        return true;
    }

    /// <summary>A key went up. Returns whether the keyboard uses the key.</summary>
    public bool KeyUp(char key)
    {
        int pitch;
        lock (_lock)
        {
            if (!Handles(key))
            {
                return false;
            }

            if (!_held.Remove(key, out pitch))
            {
                return true;
            }
        }

        _send([0x80, (byte)pitch, 0]);
        return true;
    }

    /// <summary>Releases every held key (e.g. the window lost focus, so its key-up events will not come).</summary>
    public void ReleaseAll()
    {
        List<int> pitches;
        lock (_lock)
        {
            pitches = [.. _held.Values];
            _held.Clear();
        }

        foreach (var pitch in pitches)
        {
            _send([0x80, (byte)pitch, 0]);
        }
    }
}
