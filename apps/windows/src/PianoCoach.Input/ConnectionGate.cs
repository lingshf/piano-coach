namespace PianoCoach.Input;

/// <summary>
/// R2.3 / D5: only notes from the connection the user opened are played notes. Each connect starts a new
/// connection; after a disconnect, switch or loss, notes still queued from an older connection are dropped.
/// Thread-safe: device callbacks tag notes with their connection, the consumer asks <see cref="IsCurrent"/>
/// right before grading.
/// </summary>
public sealed class ConnectionGate
{
    private readonly object _lock = new();
    private int _current;
    private bool _open;

    /// <summary>Starts a new connection (numbered from 1) and makes it the only accepted one.</summary>
    public int Connect()
    {
        lock (_lock)
        {
            _open = true;
            return ++_current;
        }
    }

    /// <summary>Disconnect or switch away: no connection is accepted until the next <see cref="Connect"/>.</summary>
    public void Close()
    {
        lock (_lock)
        {
            _open = false;
        }
    }

    /// <summary>The device of <paramref name="connection"/> was lost. Returns false if it was no longer current.</summary>
    public bool Lose(int connection)
    {
        lock (_lock)
        {
            if (!_open || connection != _current)
            {
                return false;
            }
            _open = false;
            return true;
        }
    }

    public bool IsCurrent(int connection)
    {
        lock (_lock)
        {
            return _open && connection == _current;
        }
    }
}
