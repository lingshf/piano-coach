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
                using var mutex = new Mutex(false, MutexName);
                try
                {
                    if (!mutex.WaitOne(LockTimeout))
                    {
                        throw new IOException("The practice history is in use by another Piano Coach window. Try again.");
                    }
                }
                catch (AbandonedMutexException)
                {
                    // An owner ended without releasing it (a crash); its write either moved into place or left a partial file.
                }

                try
                {
                    var entries = Read(out var setAside);
                    if (change is not null)
                    {
                        var changed = change(entries);
                        if (changed.Any(e => !PracticeHistory.IsValid(e)))
                        {
                            // Saving it would make the whole file unreadable next time; keep the history as it is.
                            throw new IOException($"The session could not be saved: some of its values are out of range (for example a session longer than {PracticeHistory.MaxDuration.TotalDays:0} days).");
                        }

                        entries = changed;
                        Write(entries);
                    }

                    return new HistoryState(entries, setAside);
                }
                finally
                {
                    mutex.ReleaseMutex();
                }
            }).ConfigureAwait(false);
        }
        finally
        {
            _gate.Release();
        }
    }

    public void Dispose() => _gate.Dispose();

    private static readonly TimeSpan LockTimeout = TimeSpan.FromSeconds(10);

    /// <summary>One lock name per history file (by full path, case-insensitive like the file system), shared by every process of this user's session.</summary>
    private string MutexName => @"Local\PianoCoach.History." +
        Convert.ToHexString(System.Security.Cryptography.SHA256.HashData(System.Text.Encoding.UTF8.GetBytes(FilePath.ToUpperInvariant())));

    private IReadOnlyList<HistoryEntry> Read(out string? setAside)
    {
        setAside = null;
        var dir = Path.GetDirectoryName(FilePath)!;
        if (Directory.Exists(dir))
        {
            // Partial files of a write that was cut short (crash, power loss); the history file itself is still whole.
            foreach (var partial in Directory.EnumerateFiles(dir, Path.GetFileName(FilePath) + ".*.partial"))
            {
                File.Delete(partial);
            }
        }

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
            var aside = Enumerable.Range(0, int.MaxValue)
                .Select(i => FilePath + (i == 0 ? ".unreadable" : $".unreadable-{i}"))
                .First(p => !File.Exists(p));
            File.Move(FilePath, aside); // throws if it cannot be kept; then nothing is written over it
            setAside = Path.GetFileName(aside);
            return [];
        }
    }

    private void Write(IReadOnlyList<HistoryEntry> entries)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
        var partial = $"{FilePath}.{Guid.NewGuid():N}.partial";
        try
        {
            using (var stream = new FileStream(partial, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            using (var writer = new StreamWriter(stream, new System.Text.UTF8Encoding(false)))
            {
                writer.Write(PracticeHistory.Encode(entries));
                writer.Flush();
                stream.Flush(flushToDisk: true);
            }

            File.Move(partial, FilePath, overwrite: true);
        }
        catch
        {
            try
            {
                File.Delete(partial);
            }
            catch (Exception cleanup) when (cleanup is IOException or UnauthorizedAccessException)
            {
            }

            throw;
        }
    }
}
