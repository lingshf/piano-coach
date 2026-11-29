namespace PianoCoach.Practice;

public enum SaveOutcome
{
    Saved,
    Failed,
    TimedOut,
}

/// <summary>
/// A practice report on its way into a history that must not be lost silently (R4.4: a stopped practice on close or on a
/// profile switch). <see cref="TryAsync"/> waits a bounded time; after a failure or a timeout the report is kept, and trying
/// again first waits for a write that is still running, then writes again. The entry keeps its id, so it is saved once.
/// </summary>
public sealed class PendingSave(HistoryStore store, HistoryEntry entry)
{
    private Task? _write;

    public HistoryStore Store { get; } = store;

    public HistoryEntry Entry { get; } = entry;

    /// <summary>Why the last try failed, or null.</summary>
    public string? Error { get; private set; }

    public bool Saved => _write is { IsCompletedSuccessfully: true };

    public async Task<SaveOutcome> TryAsync(TimeSpan limit)
    {
        if (_write is null || _write.IsFaulted || _write.IsCanceled)
        {
            _write = Store.UpdateAsync(list => PracticeHistory.Add(list, Entry));
        }

        var write = _write;
        if (await Task.WhenAny(write, Task.Delay(limit)).ConfigureAwait(false) != write)
        {
            Error = "The history file is still busy (another Piano Coach window may be using it).";
            return SaveOutcome.TimedOut;
        }

        try
        {
            await write.ConfigureAwait(false);
            Error = null;
            return SaveOutcome.Saved;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ObjectDisposedException)
        {
            Error = e.Message;
            return SaveOutcome.Failed;
        }
    }
}

/// <summary>
/// Every stopped-practice save of this window that is not known to be written yet: those started when the player left a
/// practice (restart, another score, another profile) and the one made on close. Closing waits for all of them (R4.4).
/// </summary>
public sealed class PendingSaves
{
    private readonly Lock _lock = new();
    private readonly List<PendingSave> _saves = [];

    public PendingSave Add(PendingSave save)
    {
        lock (_lock)
        {
            _saves.Add(save);
        }

        return save;
    }

    /// <summary>Whether any save is not written yet.</summary>
    public bool Any
    {
        get
        {
            lock (_lock)
            {
                _saves.RemoveAll(s => s.Saved);
                return _saves.Count > 0;
            }
        }
    }

    /// <summary>Tries every unwritten save at once within <paramref name="limit"/>; returns those still not saved (failed or busy).</summary>
    public async Task<IReadOnlyList<PendingSave>> TryAllAsync(TimeSpan limit)
    {
        PendingSave[] open;
        lock (_lock)
        {
            _saves.RemoveAll(s => s.Saved);
            open = [.. _saves];
        }

        var outcomes = await Task.WhenAll(open.Select(s => s.TryAsync(limit))).ConfigureAwait(false);
        lock (_lock)
        {
            _saves.RemoveAll(s => s.Saved);
        }

        return [.. open.Where((_, i) => outcomes[i] != SaveOutcome.Saved)];
    }
}
