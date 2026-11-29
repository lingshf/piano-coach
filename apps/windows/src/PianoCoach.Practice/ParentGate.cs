using System.Globalization;

namespace PianoCoach.Practice;

/// <summary>
/// Parent check before the parent area (W16): the sum of two two-digit numbers. A right answer opens the gate for
/// <see cref="OpenFor"/>; a wrong one asks a new question. Profile changes are refused while it is closed.
/// </summary>
public sealed class ParentGate(Func<DateTimeOffset>? now = null, Random? random = null)
{
    public static readonly TimeSpan OpenFor = TimeSpan.FromMinutes(5);

    private readonly Func<DateTimeOffset> _now = now ?? (() => DateTimeOffset.UtcNow);
    private readonly Random _random = random ?? Random.Shared;
    private DateTimeOffset? _openedAt;

    public int A { get; private set; }
    public int B { get; private set; }

    public string Question => $"{A} + {B} = ?";

    public bool IsOpen => _openedAt is { } t && _now() - t < OpenFor;

    /// <summary>Asks a new question: two numbers from 10 to 99.</summary>
    public string Ask()
    {
        A = _random.Next(10, 100);
        B = _random.Next(10, 100);
        return Question;
    }

    /// <summary>Opens the gate if <paramref name="answer"/> is the sum; otherwise asks a new question and stays closed.</summary>
    public bool TryAnswer(string? answer)
    {
        if (A > 0 && int.TryParse(answer?.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out var sum) && sum == A + B)
        {
            _openedAt = _now();
            A = B = 0;
            return true;
        }

        Ask();
        return false;
    }

    public void Close() => _openedAt = null;
}
