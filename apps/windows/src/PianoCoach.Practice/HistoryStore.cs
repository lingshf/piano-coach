namespace PianoCoach.Practice;

/// <summary>The history after a load or change. <paramref name="SetAsideAs"/> names the file an unreadable history was moved to, on the call that moved it.</summary>
public sealed record HistoryState(IReadOnlyList<HistoryEntry> Entries, string? SetAsideAs);

/// <summary>
/// <c>history.json</c> in the app's private local folder (R4.4; never uploaded). Loads, changes and saves run one at a time
/// off the caller's thread, also across windows and app instances (a lock per file), and every change is applied to the
/// history as it is on disk at that moment, so no owner undoes another's save or delete. Writes go to a new partial file
/// that is flushed and then moved over the old file, so a failed write or a crash never leaves half a history.
/// A file that cannot be read is moved aside to <c>history.json.unreadable</c> (or <c>.unreadable-N</c>), never overwritten.
/// </summary>
public sealed class HistoryStore(string path) : IDisposable
{
    private readonly SemaphoreSlim _gate = new(1, 1);

    public string FilePath { get; } = Path.GetFullPath(path);

    public Task<HistoryState> LoadAsync() => UpdateAsync(null);

    /// <summary>Applies <paramref name="change"/> to the saved history and saves it; throws <see cref="IOException"/> if it cannot be read, set aside or saved.</summary>
    public async Task<HistoryState> UpdateAsync(Func<IReadOnlyList<HistoryEntry>, IReadOnlyList<HistoryEntry>>? change)
    {
        await _gate.WaitAsync().ConfigureAwait(false);
        try
        {
            return await Task.Run(() =>
            {
                // The whole read-change-write holds the lock for this file across processes, and always starts from the
                // file as it is now: another window or app instance may have saved or deleted sessions since.
                return LocalFile.Locked(MutexName(FilePath), "The practice history is in use by another Piano Coach window. Try again.", () =>
                {
                    var entries = Read(out var setAside);
                    if (change is not null)
                    {
                        if (File.Exists(RetiredPath(FilePath)))
                        {
                            // Its profile was deleted (or its sessions moved into a profile); never bring the file back.
                            throw new IOException("This history is no longer in use (its profile was deleted), so the session was not saved.");
                        }

                        var changed = change(entries);
                        if (changed.Any(e => !PracticeHistory.IsValid(e)))
                        {
                            // Saving it would make the whole file unreadable next time; keep the history as it is.
                            throw new IOException($"The session could not be saved: some of its values are out of range (for example a session longer than {PracticeHistory.MaxDuration.TotalDays:0} days).");
                        }

                        entries = changed;
                        LocalFile.WriteWhole(FilePath, PracticeHistory.Encode(entries));
                    }

                    return new HistoryState(entries, setAside);
                });
            }).ConfigureAwait(false);
        }
        finally
        {
            _gate.Release();
        }
    }

    public void Dispose() => _gate.Dispose();

    /// <summary>The marker that retires a history file: saves to it are refused from then on (W16 profile delete and migration).</summary>
    internal static string RetiredPath(string historyPath) => historyPath + ".retired";

    internal static string MutexName(string historyPath) => LocalFile.MutexName("History", Path.GetFullPath(historyPath));

    private IReadOnlyList<HistoryEntry> Read(out string? setAside)
    {
        setAside = null;
        LocalFile.DeletePartials(FilePath);
        if (!File.Exists(FilePath))
        {
            return [];
        }

        try
        {
            return PracticeHistory.Decode(File.ReadAllText(FilePath));
        }
        catch (Exception e) when (e is FormatException or System.Text.DecoderFallbackException)
        {
            setAside = LocalFile.SetAside(FilePath); // throws if it cannot be kept; then nothing is written over it
            return [];
        }
    }
}
