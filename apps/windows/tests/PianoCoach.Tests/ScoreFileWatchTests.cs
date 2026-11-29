using System.Text;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Reload after an outside edit (MuseScore, Audiveris): one report per new content, then the place is kept.</summary>
public sealed class ScoreFileWatchTests : IDisposable
{
    private static readonly TimeSpan Debounce = TimeSpan.FromMilliseconds(300);
    private readonly string _dir = Directory.CreateTempSubdirectory("pc-watch-").FullName;
    private readonly ManualTime _time = new();

    public void Dispose() => Directory.Delete(_dir, true);

    private (ScoreFileWatch Watch, List<string> Changes, string Path) Watch(string initial = "v1")
    {
        var path = Path.Combine(_dir, "score.musicxml");
        File.WriteAllText(path, initial);
        var watch = new ScoreFileWatch(path, Debounce, _time, watchFileSystem: false);
        var changes = new List<string>();
        watch.Changed += (_, content) => changes.Add(Encoding.UTF8.GetString(content));
        return (watch, changes, path);
    }

    [Fact]
    public void ABurstOfWritesIsReportedOnceAfterTheDebounce()
    {
        var (watch, changes, path) = Watch();
        using var _ = watch;
        File.WriteAllText(path, "v");
        watch.Notify();
        _time.Advance(TimeSpan.FromMilliseconds(200));
        File.WriteAllText(path, "v2");
        watch.Notify();
        _time.Advance(TimeSpan.FromMilliseconds(200));
        Assert.Empty(changes); // still writing

        _time.Advance(TimeSpan.FromMilliseconds(100));
        Assert.Equal(["v2"], changes);
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Equal(["v2"], changes);
    }

    [Fact]
    public void SavingTheSameContentOrTheAppsOwnWriteIsNotAChange()
    {
        var (watch, changes, path) = Watch();
        using var _ = watch;
        File.WriteAllText(path, "v1");
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Empty(changes);

        watch.Expect(Encoding.UTF8.GetBytes("mine"));
        File.WriteAllText(path, "mine");
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Empty(changes);

        File.WriteAllText(path, "v1");
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Equal(["v1"], changes);
    }

    [Fact]
    public void AMissingOrLockedFileIsRetriedNotReported()
    {
        var (watch, changes, path) = Watch();
        using var _ = watch;
        File.Delete(path); // an editor deletes, then renames its temporary file into place
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Empty(changes);

        using (var locked = new FileStream(path, FileMode.CreateNew, FileAccess.Write, FileShare.None))
        {
            locked.Write("v2"u8);
            _time.Advance(Debounce);
            Assert.Empty(changes);
        }

        _time.Advance(Debounce);
        Assert.Equal(["v2"], changes);
    }

    [Fact]
    public void NothingIsReportedAfterDispose()
    {
        var (watch, changes, path) = Watch();
        File.WriteAllText(path, "v2");
        watch.Notify();
        watch.Dispose();
        _time.Advance(Debounce);
        watch.Notify();
        _time.Advance(Debounce);
        Assert.Empty(changes);
    }

    [Fact]
    public async Task SeesARealEditorsRenameIntoPlace()
    {
        var path = Path.Combine(_dir, "real.musicxml");
        await File.WriteAllTextAsync(path, "v1");
        using var watch = new ScoreFileWatch(path, TimeSpan.FromMilliseconds(150));
        var changed = new TaskCompletionSource<string>(TaskCreationOptions.RunContinuationsAsynchronously);
        watch.Changed += (_, content) => changed.TrySetResult(Encoding.UTF8.GetString(content));
        var temp = Path.Combine(_dir, "real.musicxml.tmp");
        await File.WriteAllTextAsync(temp, "v2");
        File.Move(temp, path, true);
        Assert.Equal("v2", await changed.Task.WaitAsync(TimeSpan.FromSeconds(15)));
    }

    [Theory]
    [InlineData(true, 5, 12, 2, 300.0, 20, 3, true, 5, 12, 2, 300.0)] // unchanged
    [InlineData(true, 5, 12, 2, 300.0, 8, 1, true, 5, 8, 1, 300.0)] // measures and a repeat were removed
    [InlineData(false, 15, 18, 1, -4.0, 10, 1, false, 10, 10, 1, 0.0)]
    [InlineData(true, 0, 0, 0, 0.0, 0, 0, true, 1, 1, 1, 0.0)]
    public void ThePlaceIsKeptWithinTheNewScore(
        bool section, int from, int to, int pass, double scroll, int last, int passes,
        bool wantSection, int wantFrom, int wantTo, int wantPass, double wantScroll)
    {
        Assert.Equal(
            new PracticePlace(wantSection, wantFrom, wantTo, wantPass, wantScroll),
            new PracticePlace(section, from, to, pass, scroll).Clamp(last, passes));
    }

    /// <summary>A clock that only moves when the test says so; due timers fire on the test thread.</summary>
    private sealed class ManualTime : TimeProvider
    {
        private readonly List<ManualTimer> _timers = [];
        private TimeSpan _now;

        public override ITimer CreateTimer(TimerCallback callback, object? state, TimeSpan dueTime, TimeSpan period)
        {
            var timer = new ManualTimer(this, callback, state);
            timer.Change(dueTime, period);
            _timers.Add(timer);
            return timer;
        }

        public void Advance(TimeSpan by)
        {
            _now += by;
            foreach (var t in _timers.Where(t => t.Due is { } due && due <= _now).ToList())
            {
                t.Due = null;
                t.Fire();
            }
        }

        private sealed class ManualTimer(ManualTime time, TimerCallback callback, object? state) : ITimer
        {
            public TimeSpan? Due { get; set; }

            public void Fire() => callback(state);

            public bool Change(TimeSpan dueTime, TimeSpan period)
            {
                Due = dueTime == Timeout.InfiniteTimeSpan ? null : time._now + dueTime;
                return true;
            }

            public void Dispose() => Due = null;

            public ValueTask DisposeAsync()
            {
                Dispose();
                return ValueTask.CompletedTask;
            }
        }
    }
}
