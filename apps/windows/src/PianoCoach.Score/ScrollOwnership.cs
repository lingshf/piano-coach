namespace PianoCoach.Score;

/// <summary>
/// Tells the score view's own scrolls (following, re-layout, zoom) from the user's by the offset each one settles at,
/// not by time: a settled offset the view did not ask for is the user's, even in the middle of a zoom or re-layout.
/// </summary>
public sealed class ScrollOwnership
{
    private const double Tolerance = 2;
    private readonly List<double> _expected = [];
    private int _unpredictable;
    private double? _last;

    /// <summary>True once the user has moved the view since <see cref="LayoutStarted"/>.</summary>
    public bool UserMoved { get; private set; }

    /// <summary>The view asked to settle at <paramref name="offset"/>.</summary>
    public void Ours(double offset)
    {
        _expected.Add(offset);
        if (_expected.Count > 16)
        {
            _expected.RemoveAt(0); // asked for but never reported (the view was already there)
        }
    }

    /// <summary>The view made one move whose offset it cannot predict (resetting a pinch's zoom factor).</summary>
    public void OursAnywhere() => _unpredictable++;

    /// <summary>A zoom, resize or new score: positions from before it no longer say anything about the user.</summary>
    public void LayoutStarted() => UserMoved = false;

    /// <summary>The view settled at <paramref name="offset"/>; true if that was the user's doing.</summary>
    public bool Settled(double offset)
    {
        var last = _last;
        _last = offset;
        var i = _expected.FindIndex(e => Math.Abs(e - offset) <= Tolerance);
        if (i >= 0)
        {
            _expected.RemoveRange(0, i + 1);
            return false;
        }

        if (_unpredictable > 0)
        {
            _unpredictable--;
            return false;
        }

        if (last is { } l && Math.Abs(l - offset) <= Tolerance)
        {
            return false; // the view did not move (a re-measure or a zoom factor reset)
        }

        _expected.Clear();
        UserMoved = true;
        return true;
    }
}

/// <summary>Lays a score out again for another width, telling a closed window (nothing to report) from a real failure.</summary>
public static class ScoreRelayout
{
    public static async Task<(IReadOnlyList<SvgForDirect2D.Page>? Pages, string? Error)> TryAsync(
        Func<int, Task<IReadOnlyList<SvgForDirect2D.Page>>> render, int width)
    {
        try
        {
            return (await render(width), null);
        }
        catch (ObjectDisposedException)
        {
            return (null, null);
        }
        catch (Exception ex) when (ex is FormatException or InvalidOperationException or ArgumentException or IOException)
        {
            return (null, ex.Message);
        }
    }
}
