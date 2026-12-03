using System.Text.Json;
using System.Text.Json.Nodes;

namespace PianoCoach.Score;

/// <summary>
/// The fingers the user set, per piece (by piece id), each by note index with the pitch it was set on (docs/fingering.md).
/// Saved as one JSON file: {"pieces": {"&lt;piece id&gt;": {"&lt;index&gt;": {"pitch": "C4", "finger": 2}}}}; finger 0 shows none.
/// </summary>
public sealed class FingerMarks
{
    private readonly Dictionary<string, Dictionary<int, FingerMark>> _pieces;

    private FingerMarks(Dictionary<string, Dictionary<int, FingerMark>> pieces) => _pieces = pieces;

    public static FingerMarks Empty() => new([]);

    /// <summary>The marks in <paramref name="file"/>; none when it does not exist. Unusable entries are left out.</summary>
    /// <exception cref="IOException">The file exists but cannot be read.</exception>
    /// <exception cref="UnauthorizedAccessException">The file exists but cannot be read.</exception>
    /// <exception cref="JsonException">The file is not JSON or not a JSON object.</exception>
    public static FingerMarks Load(string file)
    {
        string text;
        try
        {
            text = File.ReadAllText(file);
        }
        catch (Exception ex) when (ex is FileNotFoundException or DirectoryNotFoundException)
        {
            return Empty();
        }

        var pieces = new Dictionary<string, Dictionary<int, FingerMark>>(StringComparer.Ordinal);
        if (JsonNode.Parse(text) is not JsonObject root)
        {
            throw new JsonException("The fingering file is not a JSON object");
        }

        if (root["pieces"] is JsonObject all)
        {
            foreach (var (piece, notes) in all)
            {
                if (notes is not JsonObject marks)
                {
                    continue;
                }

                var map = new Dictionary<int, FingerMark>();
                foreach (var (key, mark) in marks)
                {
                    if (int.TryParse(key, out var index) && index >= 0
                        && mark is JsonObject m && m["pitch"] is JsonValue p && p.TryGetValue<string>(out var pitch)
                        && m["finger"] is JsonValue f && f.TryGetValue<int>(out var finger) && finger is >= 0 and <= 5)
                    {
                        map[index] = new FingerMark(pitch, finger);
                    }
                }

                if (map.Count > 0)
                {
                    pieces[piece] = map;
                }
            }
        }

        return new FingerMarks(pieces);
    }

    /// <summary>The marks on <paramref name="piece"/> (a copy).</summary>
    public IReadOnlyDictionary<int, FingerMark> Of(string piece) =>
        _pieces.TryGetValue(piece, out var marks) ? new Dictionary<int, FingerMark>(marks) : new Dictionary<int, FingerMark>();

    /// <summary>Sets the finger on a note (0 for none), or with null removes the mark so the score or a suggestion shows again.</summary>
    public void Set(string piece, int index, string pitch, int? finger)
    {
        if (finger is { } f)
        {
            if (f is < 0 or > 5)
            {
                throw new ArgumentOutOfRangeException(nameof(finger), f, "A finger is 0 (none) to 5.");
            }

            if (!_pieces.TryGetValue(piece, out var marks))
            {
                _pieces[piece] = marks = [];
            }

            marks[index] = new FingerMark(pitch, f);
        }
        else if (_pieces.TryGetValue(piece, out var marks) && marks.Remove(index) && marks.Count == 0)
        {
            _pieces.Remove(piece);
        }
    }

    /// <summary>Writes the marks to <paramref name="file"/> (through a temporary file, so a failed write keeps the old one).</summary>
    public void Save(string file)
    {
        var pieces = new JsonObject();
        foreach (var (piece, marks) in _pieces.OrderBy(p => p.Key, StringComparer.Ordinal))
        {
            var notes = new JsonObject();
            foreach (var (index, mark) in marks.OrderBy(m => m.Key))
            {
                notes[index.ToString(System.Globalization.CultureInfo.InvariantCulture)] = new JsonObject { ["pitch"] = mark.Pitch, ["finger"] = mark.Finger };
            }

            pieces[piece] = notes;
        }

        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(file))!);
        var temp = file + ".tmp";
        File.WriteAllText(temp, new JsonObject { ["pieces"] = pieces }.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));
        File.Move(temp, file, overwrite: true);
    }
}
