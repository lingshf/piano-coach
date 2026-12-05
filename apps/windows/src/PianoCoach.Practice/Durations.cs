using System.Globalization;

namespace PianoCoach.Practice;

/// <summary>Practice durations as a clock: m:ss under an hour, h:mm:ss from one hour on, so long sessions keep their hours.</summary>
public static class Durations
{
    public static string Clock(TimeSpan time)
    {
        var t = TimeSpan.FromSeconds(Math.Floor(Math.Max(0, time.TotalSeconds)));
        var hours = (long)t.TotalHours;
        return hours > 0
            ? string.Create(CultureInfo.InvariantCulture, $"{hours}:{t.Minutes:00}:{t.Seconds:00}")
            : string.Create(CultureInfo.InvariantCulture, $"{t.Minutes}:{t.Seconds:00}");
    }

    public static string Clock(double milliseconds) => Clock(TimeSpan.FromMilliseconds(milliseconds));
}
