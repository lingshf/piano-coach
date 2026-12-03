using PianoCoach.Score;
using Xunit;

namespace PianoCoach.Tests;

public sealed class OmrLogsTests : IDisposable
{
    private readonly string _dir = Path.Combine(Path.GetTempPath(), "pc-omrlogs-" + Guid.NewGuid().ToString("N"));

    public void Dispose()
    {
        if (Directory.Exists(_dir))
        {
            Directory.Delete(_dir, true);
        }
    }

    [Fact]
    public void TheLogOfAFailedRecognitionOutlivesItsWorkFolder()
    {
        var work = Path.Combine(_dir, "song-20261203-101500");
        Directory.CreateDirectory(Path.Combine(work, "input"));
        var log = Path.Combine(work, "song-20261203T1015.log");
        File.WriteAllText(log, "WARN Timeout 120 seconds for step BEAMS");
        File.WriteAllText(Path.Combine(work, "input", "song.png"), "image");
        var failed = Path.Combine(_dir, "failed");

        var kept = OmrLogs.KeepFailure(work, failed, log);
        Directory.Delete(work, true);

        Assert.Equal(Path.Combine(failed, "song-20261203-101500", "song-20261203T1015.log"), kept);
        Assert.Equal("WARN Timeout 120 seconds for step BEAMS", File.ReadAllText(kept!));
        Assert.Single(Directory.GetFiles(failed, "*", SearchOption.AllDirectories)); // logs only, not the images
    }

    [Fact]
    public void OnlyTheNewestFailuresAreKept()
    {
        var failed = Path.Combine(_dir, "failed");
        for (var i = 0; i < OmrLogs.Keep + 3; i++)
        {
            var work = Path.Combine(_dir, $"page-{i:00}");
            Directory.CreateDirectory(work);
            File.WriteAllText(Path.Combine(work, "a.log"), $"{i}");
            OmrLogs.KeepFailure(work, failed, null);
            Directory.SetCreationTimeUtc(Path.Combine(failed, $"page-{i:00}"), new DateTime(2026, 12, 3, 10, 0, 0, DateTimeKind.Utc).AddMinutes(i));
        }

        var left = Directory.GetDirectories(failed).Select(Path.GetFileName).Order(StringComparer.Ordinal).ToArray();
        Assert.Equal(OmrLogs.Keep, left.Length);
        Assert.Equal("page-03", left[0]);
        Assert.Equal("page-12", left[^1]);
    }

    [Fact]
    public void NothingIsKeptWithoutALog()
    {
        var work = Path.Combine(_dir, "empty");
        Directory.CreateDirectory(work);
        Assert.Null(OmrLogs.KeepFailure(work, Path.Combine(_dir, "failed"), null));
        Assert.False(Directory.Exists(Path.Combine(_dir, "failed")));
    }

    [Fact]
    public void AFolderHeldAtCancelIsRemovedOnceReleased()
    {
        var work = Path.Combine(_dir, "song-20261203-033648");
        Directory.CreateDirectory(work);
        var log = Path.Combine(work, "song.log");
        File.WriteAllText(log, "INFO cancelled");
        var outside = Path.Combine(Path.GetTempPath(), "pc-omr-outside-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(outside);
        try
        {
            OmrLogs.MarkForDeletion(_dir, work);
            OmrLogs.MarkForDeletion(_dir, outside); // never removed: not an OMR folder
            using (new FileStream(log, FileMode.Open, FileAccess.Read, FileShare.None))
            {
                Assert.Equal(1, OmrLogs.DeletePending(_dir)); // still held, stays listed
                Assert.True(Directory.Exists(work));
            }

            Assert.Equal(0, OmrLogs.DeletePending(_dir));
            Assert.False(Directory.Exists(work));
            Assert.True(Directory.Exists(outside));
            Assert.False(File.Exists(Path.Combine(_dir, OmrLogs.PendingFile)));
        }
        finally
        {
            Directory.Delete(outside, true);
        }
    }
}
