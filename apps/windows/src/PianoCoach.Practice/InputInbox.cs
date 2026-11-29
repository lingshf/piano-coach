namespace PianoCoach.Practice;

/// <summary>
/// Orders played input with the advancement of time (R6.5/R6.6). Any thread may <see cref="Add"/>: the arrival time is
/// stamped under the same lock that <see cref="Drain"/> reads the clock under, so every input stamped at or before a
/// drain's time is handed out by that drain, in arrival order, and any later input is stamped no earlier than it.
/// Callers grade only up to <see cref="Watermark"/>, so no window expires before input that arrived inside it.
/// </summary>
public sealed class InputInbox<T>
{
    private readonly object _gate = new();
    private readonly Func<long> _clock;
    private List<(long Time, T Item)> _pending = [];
    private bool _draining;
    private long? _closedAt;

    public InputInbox(Func<long> clock) => _clock = clock;

    /// <summary>All input stamped at or before this time has been handed out to the drain callback.</summary>
    public long Watermark { get; private set; }

    public long Add(T item)
    {
        lock (_gate)
        {
            var time = _clock();
            if (_closedAt is null)
            {
                _pending.Add((time, item));
            }

            return time;
        }
    }

    /// <summary>
    /// Ends the input at the time read now: whatever arrived before is still handed out by the next <see cref="Drain"/>,
    /// anything added later is dropped, and time stops there (however late the drain runs, the watermark stays at the
    /// closing time). Returns that time.
    /// </summary>
    public long Close()
    {
        lock (_gate)
        {
            return _closedAt ??= _clock();
        }
    }

    /// <summary>
    /// Hands pending input to <paramref name="handle"/> in arrival order, then advances <see cref="Watermark"/> to the
    /// clock read with them. While an item is handled the watermark is its time. Re-entrant calls hand out nothing and
    /// return the current watermark. Call on one thread (the UI thread).
    /// </summary>
    public long Drain(Action<long, T> handle)
    {
        if (_draining)
        {
            return Watermark;
        }

        _draining = true;
        try
        {
            List<(long Time, T Item)> items;
            long now;
            lock (_gate)
            {
                now = _closedAt ?? _clock();
                items = _pending;
                _pending = [];
            }

            foreach (var (time, item) in items)
            {
                Watermark = Math.Max(Watermark, time);
                handle(time, item);
            }

            // Input added while these were handled is stamped no earlier than now and waits for the next drain.
            Watermark = Math.Max(Watermark, now);
            return Watermark;
        }
        finally
        {
            _draining = false;
        }
    }
}
