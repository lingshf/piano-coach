namespace PianoCoach.Score;

/// <summary>
/// The Audiveris logs of failed recognitions, kept in Omr\failed\&lt;recognition&gt; after its work folder is removed so
/// the path shown in the error stays valid; only the newest <see cref="Keep"/> are kept.
/// </summary>
public static class OmrLogs
{
    public const int Keep = 10;

    /// <summary>
    /// Copies the .log files of <paramref name="work"/> (and <paramref name="log"/>, if it is elsewhere) into
    /// <paramref name="failedDir"/>\&lt;name of work&gt; and removes the oldest kept folders beyond <see cref="Keep"/>.
    /// Returns the kept copy of <paramref name="log"/> (or of the first log found), or null when there was none.
    /// </summary>
    public static string? KeepFailure(string work, string failedDir, string? log)
    {
        ArgumentNullException.ThrowIfNull(work);
        ArgumentNullException.ThrowIfNull(failedDir);
        var logs = new List<string>();
        if (Directory.Exists(work))
        {
            logs.AddRange(Directory.EnumerateFiles(work, "*.log", SearchOption.AllDirectories));
        }

        if (log is not null && File.Exists(log) && !logs.Contains(log, StringComparer.OrdinalIgnoreCase))
        {
            logs.Insert(0, log);
        }

        if (logs.Count == 0)
        {
            return null;
        }

        var target = Path.Combine(failedDir, Path.GetFileName(Path.TrimEndingDirectorySeparator(work)));
        Directory.CreateDirectory(target);
        string? kept = null;
        foreach (var file in logs)
        {
            var copy = Path.Combine(target, Path.GetFileName(file));
            File.Copy(file, copy, true);
            if (kept is null || string.Equals(file, log, StringComparison.OrdinalIgnoreCase))
            {
                kept = copy;
            }
        }

        Prune(failedDir, target);
        return kept;
    }

    /// <summary>The list, in the OMR folder, of recognition folders that could not be removed yet.</summary>
    public const string PendingFile = "pending-delete.txt";

    private static readonly Lock PendingLock = new();

    /// <summary>
    /// Notes that <paramref name="dir"/> (a folder inside <paramref name="omrDir"/>) is to be removed by
    /// <see cref="DeletePending"/>: just after a cancel, Audiveris may hold its log until its Java process has exited.
    /// </summary>
    public static void MarkForDeletion(string omrDir, string dir)
    {
        ArgumentNullException.ThrowIfNull(omrDir);
        ArgumentNullException.ThrowIfNull(dir);
        lock (PendingLock)
        {
            Directory.CreateDirectory(omrDir);
            File.AppendAllLines(Path.Combine(omrDir, PendingFile), [Path.GetFullPath(dir)]);
        }
    }

    /// <summary>
    /// Removes the folders <see cref="MarkForDeletion"/> listed (only those inside <paramref name="omrDir"/>) and
    /// keeps in the list those still held. Returns how many are left.
    /// </summary>
    public static int DeletePending(string omrDir)
    {
        ArgumentNullException.ThrowIfNull(omrDir);
        lock (PendingLock)
        {
            return DeletePendingLocked(omrDir);
        }
    }

    private static int DeletePendingLocked(string omrDir)
    {
        var list = Path.Combine(omrDir, PendingFile);
        if (!File.Exists(list))
        {
            return 0;
        }

        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(omrDir)) + Path.DirectorySeparatorChar;
        var left = new List<string>();
        foreach (var dir in File.ReadAllLines(list).Select(l => l.Trim()).Where(l => l.Length > 0).Distinct(StringComparer.OrdinalIgnoreCase))
        {
            if (!Path.GetFullPath(dir).StartsWith(root, StringComparison.OrdinalIgnoreCase))
            {
                continue;
            }

            try
            {
                if (Directory.Exists(dir))
                {
                    Directory.Delete(dir, true);
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                left.Add(dir);
            }
        }

        if (left.Count == 0)
        {
            File.Delete(list);
        }
        else
        {
            File.WriteAllLines(list, left);
        }

        return left.Count;
    }

    private static void Prune(string failedDir, string keep)
    {
        var old = new DirectoryInfo(failedDir).EnumerateDirectories()
            .Where(d => !string.Equals(d.FullName, Path.GetFullPath(keep), StringComparison.OrdinalIgnoreCase))
            .OrderByDescending(d => d.CreationTimeUtc)
            .ThenByDescending(d => d.Name, StringComparer.Ordinal)
            .Skip(Keep - 1);
        foreach (var dir in old)
        {
            try
            {
                dir.Delete(true);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                // Pruned on the next failure.
            }
        }
    }
}
