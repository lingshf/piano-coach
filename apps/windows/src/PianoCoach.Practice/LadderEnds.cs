namespace PianoCoach.Practice;

/// <summary>
/// Where the next tempo-ladder session on a piece starts (R11.5): the end step of the profile's latest saved ladder session.
/// A ladder session being saved counts until its save is settled (written and the history re-read, or failed), so an immediate
/// restart already starts there; after that only the history counts, so deleted or cleared sessions no longer do.
/// </summary>
public sealed class LadderEnds
{
    private readonly Dictionary<(object Store, string ScoreId), HistoryEntry> _pending = [];

    /// <summary>A ladder entry of <paramref name="store"/> is being saved.</summary>
    public void Saving(object store, HistoryEntry entry)
    {
        ArgumentNullException.ThrowIfNull(store);
        ArgumentNullException.ThrowIfNull(entry);
        if (entry.Ladder is not null)
        {
            _pending[(store, entry.ScoreId)] = entry;
        }
    }

    /// <summary>The save of <paramref name="entry"/> is settled: from now on the history alone says where to start.</summary>
    public void Settled(object store, HistoryEntry entry)
    {
        ArgumentNullException.ThrowIfNull(store);
        ArgumentNullException.ThrowIfNull(entry);
        if (_pending.TryGetValue((store, entry.ScoreId), out var pending) && pending.Id == entry.Id)
        {
            _pending.Remove((store, entry.ScoreId));
        }
    }

    /// <summary>The step a new ladder session on <paramref name="scoreId"/> starts at, given the loaded <paramref name="history"/> of <paramref name="store"/>.</summary>
    public int StartStep(object? store, string scoreId, IEnumerable<HistoryEntry> history)
    {
        ArgumentNullException.ThrowIfNull(history);
        var latest = history.Where(e => e.ScoreId == scoreId && e.Ladder is not null).MaxBy(e => e.FinishedAt);
        if (store is not null && _pending.TryGetValue((store, scoreId), out var pending) && (latest is null || pending.FinishedAt >= latest.FinishedAt))
        {
            latest = pending;
        }

        return latest?.Ladder?.EndStep ?? 1;
    }
}
