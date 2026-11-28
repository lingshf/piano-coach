using PianoCoach.Playback;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Demo lifetime with a fake output: pending starts, replacement and Stop→Start release order.</summary>
public class DemoPlayerTests
{
    private sealed class FakeOutput : IDemoOutput
    {
        private readonly List<string> _log = [];

        public void NoteOn(int pitch) => Add($"on{pitch}");

        public void NoteOff(int pitch) => Add($"off{pitch}");

        private void Add(string entry)
        {
            lock (_log)
            {
                _log.Add(entry);
            }
        }

        public string[] Log
        {
            get
            {
                lock (_log)
                {
                    return [.. _log];
                }
            }
        }
    }

    private static DemoPlan Plan(int pitch, double offMs) => new([new PlaybackNote(0, offMs, pitch, 1, [$"n{pitch}"])]);

    private static void WaitUntil(Func<bool> condition)
    {
        var deadline = DateTime.UtcNow.AddSeconds(5);
        while (!condition())
        {
            Assert.True(DateTime.UtcNow < deadline, "timed out");
            Thread.Sleep(5);
        }
    }

    [Fact]
    public async Task StopCancelsAPendingStart()
    {
        var output = new FakeOutput();
        var open = new TaskCompletionSource<IDemoOutput>();
        using var player = new DemoPlayer(() => open.Task, a => a());
        var stopped = 0;
        player.Stopped += () => Interlocked.Increment(ref stopped);

        var start = player.StartAsync(Plan(60, 20));
        Assert.True(player.Active);
        player.Stop();
        WaitUntil(() => Volatile.Read(ref stopped) == 1);
        Assert.False(player.Active);

        open.SetResult(output);
        Assert.False(await start);
        Thread.Sleep(50);
        Assert.Empty(output.Log);
    }

    [Fact]
    public async Task ALaterStartReplacesAPendingOne()
    {
        var output = new FakeOutput();
        var open = new TaskCompletionSource<IDemoOutput>();
        using var player = new DemoPlayer(() => open.Task, a => a());
        var played = new List<int>();
        player.ActionPlayed += a =>
        {
            lock (played)
            {
                played.Add(a.Pitch);
            }
        };
        var stopped = 0;
        player.Stopped += () => Interlocked.Increment(ref stopped);

        var first = player.StartAsync(Plan(60, 20));
        var second = player.StartAsync(Plan(62, 20));
        open.SetResult(output);

        Assert.False(await first);
        Assert.True(await second);
        WaitUntil(() => Volatile.Read(ref stopped) == 1);
        Assert.Equal(["on62", "off62"], output.Log);
        lock (played)
        {
            Assert.DoesNotContain(60, played);
        }
    }

    [Fact]
    public async Task StopThenStartReleasesTheOldNoteBeforeTheSamePitchSoundsAgain()
    {
        var output = new FakeOutput();
        using var player = new DemoPlayer(() => Task.FromResult<IDemoOutput>(output), a => a());

        Assert.True(await player.StartAsync(Plan(60, 5000)));
        WaitUntil(() => output.Log.Length == 1);
        player.Stop();
        Assert.True(await player.StartAsync(Plan(60, 5000)));
        WaitUntil(() => output.Log.Length == 3);

        Assert.Equal(["on60", "off60", "on60"], output.Log);
        Assert.True(player.Active);
    }
}
