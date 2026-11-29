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

    /// <summary>Reads a saved map; anything unreadable is an empty map, and every value is clamped.</summary>
    public static Dictionary<string, int> Parse(string? json)
    {
        try
        {
            var map = string.IsNullOrWhiteSpace(json) ? null : JsonSerializer.Deserialize<Dictionary<string, double>>(json);
            return map?.ToDictionary(kv => kv.Key, kv => Clamp(kv.Value)) ?? [];
        }
        catch (JsonException)
        {
            return [];
        }
    }

    public static string Serialize(IReadOnlyDictionary<string, int> map) =>
        JsonSerializer.Serialize(map.OrderBy(kv => kv.Key, StringComparer.Ordinal).ToDictionary(kv => kv.Key, kv => Clamp(kv.Value)));
}
