using System.Text.Json;

namespace PianoCoach.Score;

/// <summary>
/// Score zoom in percent: 100% draws Verovio's page at one SVG pixel per DIP; the systems always reflow to the view's width.
/// Zoom is remembered per profile (a small JSON map of profile id to percent).
/// </summary>
public static class ScoreZoom
{
    public const int Min = 50;
    public const int Max = 200;
    public const int Default = 100;

    /// <summary>The steps − and + (and Ctrl −/+) move between.</summary>
    public static IReadOnlyList<int> Steps { get; } = [50, 67, 75, 90, 100, 110, 125, 150, 175, 200];

    public static int Clamp(double percent) =>
        double.IsFinite(percent) ? (int)Math.Clamp(Math.Round(percent), Min, Max) : Default;

    /// <summary>The next step above <paramref name="percent"/> (a value between steps goes to the step above it).</summary>
    public static int In(int percent) => Steps.FirstOrDefault(s => s > percent, Max);

    /// <summary>The next step below <paramref name="percent"/>.</summary>
    public static int Out(int percent) => Steps.LastOrDefault(s => s < percent, Min);

    /// <summary>Reads a saved map (every value clamped); false if it is not a zoom map, so the caller does not mistake it for an empty one.</summary>
    public static bool TryParse(string? json, out Dictionary<string, int> map)
    {
        map = [];
        if (string.IsNullOrWhiteSpace(json))
        {
            return true;
        }

        try
        {
            var read = JsonSerializer.Deserialize<Dictionary<string, double>>(json);
            if (read is null)
            {
                return false;
            }

            map = read.ToDictionary(kv => kv.Key, kv => Clamp(kv.Value));
            return true;
        }
        catch (JsonException)
        {
            return false;
        }
    }

    public static string Serialize(IReadOnlyDictionary<string, int> map) =>
        JsonSerializer.Serialize(map.OrderBy(kv => kv.Key, StringComparer.Ordinal).ToDictionary(kv => kv.Key, kv => Clamp(kv.Value)));
}

/// <summary>
/// Each profile's zoom in a small JSON file. A file that cannot be read now (locked, no access) is never overwritten:
/// changes stay in memory and are merged in once it can be read. A file that is not a zoom map is set aside as
/// <c>.unreadable</c> before a new one is written. Writes go to a temporary file that then replaces the old one.
/// </summary>
public sealed class ZoomPreferences(string path)
{
    private Dictionary<string, int>? _saved;
    private readonly Dictionary<string, int> _pending = [];

    private bool _saveFailing;

    /// <summary>Why the last <see cref="Remember"/> could not save (null once it saved).</summary>
    public string? LastError { get; private set; }

    /// <summary>
    /// True if the last <see cref="Remember"/> failed and the one before it did not: the start of a run of failed saves,
    /// worth one notice. A failed read in <see cref="For"/> alone does not start a run.
    /// </summary>
    public bool NewSaveFailure { get; private set; }

    /// <summary>The zoom <paramref name="profileId"/> last used, or 100%.</summary>
    public int For(string profileId)
    {
        if (_pending.TryGetValue(profileId, out var z))
        {
            return z;
        }

        TryLoad();
        return _saved?.GetValueOrDefault(profileId, ScoreZoom.Default) ?? ScoreZoom.Default;
    }

    /// <summary>Remembers the zoom; true if it is on disk, false if it is only kept until the file can be read and written.</summary>
    public bool Remember(string profileId, int percent)
    {
        _pending[profileId] = ScoreZoom.Clamp(percent);
        if (!TryLoad())
        {
            return Failed();
        }

        var next = new Dictionary<string, int>(_saved!);
        foreach (var (id, zoom) in _pending)
        {
            next[id] = zoom;
        }

        var temp = path + ".tmp";
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
            File.WriteAllText(temp, ScoreZoom.Serialize(next));
            File.Move(temp, path, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LastError = ex.Message;
            return Failed();
        }

        _saved = next;
        _pending.Clear();
        LastError = null;
        _saveFailing = NewSaveFailure = false;
        return true;
    }

    private bool Failed()
    {
        NewSaveFailure = !_saveFailing;
        _saveFailing = true;
        return false;
    }

    private bool TryLoad()
    {
        if (_saved is not null)
        {
            return true;
        }

        try
        {
            if (!File.Exists(path))
            {
                _saved = [];
                return true;
            }

            if (!ScoreZoom.TryParse(File.ReadAllText(path), out var map))
            {
                File.Move(path, path + ".unreadable", overwrite: true);
            }

            _saved = map;
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LastError = ex.Message;
            return false;
        }
    }
}
