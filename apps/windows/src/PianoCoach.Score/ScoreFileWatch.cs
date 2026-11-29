using System.Security.Cryptography;

namespace PianoCoach.Score;

/// <summary>
/// Watches one file that another program (MuseScore, Audiveris) rewrites and reports each new content once: events are
/// debounced (editors write in bursts, often through a temporary file renamed into place) and the content is hashed, so
/// a save without changes, or a write the app announced with <see cref="Expect(byte[])"/>, reports nothing. A missing or
/// locked file is retried at the next event or after the debounce, never reported as a change.
/// </summary>
public sealed class ScoreFileWatch : IDisposable
{
    private readonly Lock _gate = new();
    private readonly TimeProvider _time;
    private readonly TimeSpan _debounce;
    private readonly Func<string, byte[]?> _read;
    private readonly FileSystemWatcher? _watcher;
    private readonly ITimer _timer;
    private byte[]? _known;
    private int _retries;
    private bool _disposed;

    /// <param name="path">The file to watch; its current content is the baseline.</param>
    /// <param name="debounce">Quiet time after the last event before the file is read.</param>
    /// <param name="watchFileSystem">False in tests that call <see cref="Notify"/> directly.</param>
    public ScoreFileWatch(string path, TimeSpan debounce, TimeProvider? time = null, bool watchFileSystem = true, Func<string, byte[]?>? read = null)
    {
        ArgumentNullException.ThrowIfNull(path);
        Path = System.IO.Path.GetFullPath(path);
        _debounce = debounce;
        _time = time ?? TimeProvider.System;
        _read = read ?? TryRead;
        _known = Hash(_read(Path));
        _timer = _time.CreateTimer(_ => Check(), null, Timeout.InfiniteTimeSpan, Timeout.InfiniteTimeSpan);
        if (watchFileSystem)
        {
            _watcher = new FileSystemWatcher(System.IO.Path.GetDirectoryName(Path)!, System.IO.Path.GetFileName(Path))
            {
                NotifyFilter = NotifyFilters.LastWrite | NotifyFilters.Size | NotifyFilters.FileName | NotifyFilters.CreationTime,
            };
            _watcher.Changed += (_, _) => Notify();
            _watcher.Created += (_, _) => Notify();
            _watcher.Renamed += (_, _) => Notify();
            _watcher.Error += (_, _) => Notify();
            _watcher.EnableRaisingEvents = true;
        }
    }

    public string Path { get; }

    /// <summary>Raised on a thread-pool thread with the new content, once per distinct content.</summary>
    public event Action<ScoreFileWatch, byte[]>? Changed;

    /// <summary>Something touched the file: (re)starts the debounce.</summary>
    public void Notify()
    {
        lock (_gate)
        {
            if (!_disposed)
            {
                _retries = 0;
                _timer.Change(_debounce, Timeout.InfiniteTimeSpan);
            }
        }
    }

    /// <summary>The app is writing <paramref name="content"/> itself: that content is not a change to report.</summary>
    public void Expect(byte[] content)
    {
        ArgumentNullException.ThrowIfNull(content);
        lock (_gate)
        {
            _known = Hash(content);
        }
    }

    public void Dispose()
    {
        lock (_gate)
        {
            _disposed = true;
        }

        _watcher?.Dispose();
        _timer.Dispose();
    }

    private void Check()
    {
        var content = _read(Path);
        byte[]? changed = null;
        lock (_gate)
        {
            if (_disposed)
            {
                return;
            }

            if (content is null)
            {
                // Missing (between delete and rename) or locked (still being written): look again shortly.
                if (++_retries <= 10)
                {
                    _timer.Change(_debounce, Timeout.InfiniteTimeSpan);
                }

                return;
            }

            var hash = Hash(content);
            if (_known is null || !hash!.AsSpan().SequenceEqual(_known))
            {
                _known = hash;
                changed = content;
            }
        }

        if (changed is not null)
        {
            Changed?.Invoke(this, changed);
        }
    }

    private static byte[]? Hash(byte[]? content) => content is null ? null : SHA256.HashData(content);

    private static byte[]? TryRead(string path)
    {
        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            return ScoreImport.ReadBounded(stream);
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or ScoreImportException)
        {
            return null;
        }
    }
}

/// <summary>Where the user was in a score, kept when the score reloads after an outside edit.</summary>
public sealed record PracticePlace(bool Section, int From, int To, int FromPass, double ScrollOffset, bool Following = true)
{
    /// <summary>The same place in a score that now has <paramref name="lastMeasure"/> measures and <paramref name="maxPass"/> passes.</summary>
    public PracticePlace Clamp(int lastMeasure, int maxPass)
    {
        var last = Math.Max(1, lastMeasure);
        var from = Math.Clamp(From, 1, last);
        var to = Math.Clamp(To, from, last);
        return this with { From = from, To = to, FromPass = Math.Clamp(FromPass, 1, Math.Max(1, maxPass)), ScrollOffset = Math.Max(0, ScrollOffset) };
    }
}
