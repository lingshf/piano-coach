using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>Practice history (R4.4): finished reports only, kept in one local file written atomically.</summary>
public sealed class HistoryTests : IDisposable
{
    private static readonly DateTimeOffset T0 = new(2026, 11, 28, 18, 0, 0, TimeSpan.Zero);
    private readonly string _dir = Directory.CreateTempSubdirectory("pianocoach-history-").FullName;

    public void Dispose()
    {
        foreach (var f in Directory.EnumerateFiles(_dir))
        {
            File.SetAttributes(f, FileAttributes.Normal);
        }

        Directory.Delete(_dir, true);
    }

    private string HistoryPath => Path.Combine(_dir, "history.json");

    private static HistoryEntry Entry(string id, int minutes, string score = "bundled:a.musicxml") =>
        new(id, score, "A", PracticeMode.Wait, "Both", null, 3, null, 3, 3, true, 1, 0, null, 60_000, T0.AddMinutes(minutes));

    [Fact]
    public void OnlyAFinishedWaitSessionMakesAnEntry()
    {
        var session = new PracticeSession([new PracticeEvent(1, 1, [60])], new Section(1, 1), 1);
        Assert.Null(PracticeHistory.FromWait("x", "s", "S", "Right", new Section(1, 1), 1, session.Report(0), T0));

        session.Play(61, 0);
        session.Play(60, 100);
        Assert.Equal(GradeResult.GoalReached, session.Play(60, 300));
        var entry = PracticeHistory.FromWait("x", "s", "S", "Right", new Section(1, 1), 1, session.Report(400), T0);

        Assert.NotNull(entry);
        Assert.Equal((PracticeMode.Wait, 2, 1, true, 1, 1, (int?)null), (entry.Mode, entry.Passes, entry.CleanPasses, entry.GoalReached, entry.WrongNotes, entry.Goal, entry.TempoPercent));
        Assert.Equal(0.5, entry.Accuracy, 6);
        Assert.Equal(300, entry.DurationMs);
        Assert.Equal(new Section(1, 1), entry.Section);
    }

    [Fact]
    public void OnlyAFinishedTempoRunMakesAnEntryWithItsTiming()
    {
        var tempo = new TempoSession([new PracticeEvent(1, 1, [60], 0), new PracticeEvent(1, 2, [62], 1)], null, 120, 100, 0);
        tempo.Start(0);
        Assert.Null(PracticeHistory.FromTempo("t", "s", "S", "Both", null, 100, tempo.Report(0), T0));

        tempo.Play(60, 0);
        tempo.Play(65, 400);
        tempo.Play(62, 650);
        var entry = PracticeHistory.FromTempo("t", "s", "S", "Both", null, 100, tempo.Report(650), T0);

        Assert.NotNull(entry);
        Assert.Equal((PracticeMode.Tempo, 1, 0, 1, 100, (int?)null), (entry.Mode, entry.Passes, entry.CleanPasses, entry.WrongNotes, entry.TempoPercent, entry.Goal));
        Assert.Equal(new TimingCounts(1, 0, 1, 0), entry.Timing);
    }

    [Fact]
    public void AddKeepsTheNewestThousandNewestFirstAndRemoveDeletesOneOrAScore()
    {
        IReadOnlyList<HistoryEntry> list = [];
        for (var i = 0; i < PracticeHistory.MaxEntries + 5; i++)
        {
            list = PracticeHistory.Add(list, Entry($"e{i}", i, i % 2 == 0 ? "bundled:a.musicxml" : "imported:b.musicxml"));
        }

        Assert.Equal(PracticeHistory.MaxEntries, list.Count);
        Assert.Equal("e1004", list[0].Id);
        Assert.Equal("e5", list[^1].Id);
        Assert.Equal(PracticeHistory.MaxEntries - 1, PracticeHistory.Remove(list, "e500").Count);
        Assert.All(PracticeHistory.RemoveScore(list, "imported:b.musicxml"), e => Assert.Equal("bundled:a.musicxml", e.ScoreId));
        Assert.Single(PracticeHistory.Add([Entry("same", 1)], Entry("same", 2)));
    }

    [Fact]
    public void EncodeDecodeRoundTripsBothModes()
    {
        var tempo = new HistoryEntry("t", "imported:x.musicxml", "Für Elise", PracticeMode.Tempo, "Left", new Section(2, 5), null, 80, 1, 0, false,
            0.75, 2, new TimingCounts(5, 1, 1, 1), 12_345, T0.AddHours(1));
        var back = PracticeHistory.Decode(PracticeHistory.Encode([Entry("w", 0), tempo]));
        Assert.Equal([tempo, Entry("w", 0)], back);
    }

    [Theory]
    [InlineData("not json")]
    [InlineData("{\"version\":2,\"entries\":[]}")]
    [InlineData("{\"version\":1}")]
    [InlineData("{\"version\":1,\"entries\":[{\"id\":\"x\"}]}")]
    [InlineData("{\"version\":1,\"entries\":[null]}")]
    public void DecodeRejectsWhatIsNotAHistoryFile(string text) =>
        Assert.Throws<FormatException>(() => PracticeHistory.Decode(text));

    [Fact]
    public async Task SavedHistoryIsReadBackAndNoPartialFileIsLeft()
    {
        using (var store = new HistoryStore(HistoryPath))
        {
            await store.UpdateAsync(l => PracticeHistory.Add(l, Entry("a", 1)));
            await store.UpdateAsync(l => PracticeHistory.Add(l, Entry("b", 2)));
        }

        using var again = new HistoryStore(HistoryPath);
        var state = await again.LoadAsync();
        Assert.Equal(["b", "a"], state.Entries.Select(e => e.Id));
        Assert.Null(state.SetAsideAs);
        Assert.Equal(["history.json"], Directory.EnumerateFiles(_dir).Select(Path.GetFileName));
    }

    [Fact]
    public async Task ADeleteBeforeTheFirstLoadAppliesToTheSavedHistory()
    {
        File.WriteAllText(HistoryPath, PracticeHistory.Encode([Entry("a", 1), Entry("b", 2)]));
        using var store = new HistoryStore(HistoryPath);
        var load = store.LoadAsync();
        var delete = store.UpdateAsync(l => PracticeHistory.Remove(l, "a"));
        await Task.WhenAll(load, delete);

        Assert.Equal(["b"], (await delete).Entries.Select(e => e.Id));
        Assert.Equal(["b"], PracticeHistory.Decode(File.ReadAllText(HistoryPath)).Select(e => e.Id));
    }

    [Fact]
    public async Task ConcurrentAddsAreAllKept()
    {
        using var store = new HistoryStore(HistoryPath);
        await Task.WhenAll(Enumerable.Range(0, 40).Select(i => store.UpdateAsync(l => PracticeHistory.Add(l, Entry($"e{i}", i)))));
        Assert.Equal(40, PracticeHistory.Decode(File.ReadAllText(HistoryPath)).Count);
    }

    [Fact]
    public async Task AnUnreadableFileIsSetAsideUnderItsOwnNameNotOverwritten()
    {
        File.WriteAllText(HistoryPath + ".unreadable", "older copy");
        File.WriteAllText(HistoryPath, "{ broken");
        using (var store = new HistoryStore(HistoryPath))
        {
            var state = await store.LoadAsync();
            Assert.Empty(state.Entries);
            Assert.Equal("history.json.unreadable-1", state.SetAsideAs);
            await store.UpdateAsync(l => PracticeHistory.Add(l, Entry("new", 1)));
        }

        Assert.Equal("older copy", File.ReadAllText(HistoryPath + ".unreadable"));
        Assert.Equal("{ broken", File.ReadAllText(HistoryPath + ".unreadable-1"));
        Assert.Equal(["new"], PracticeHistory.Decode(File.ReadAllText(HistoryPath)).Select(e => e.Id));
    }

    [Fact]
    public async Task AFailedSaveKeepsTheOldFileAndEntriesAndLeavesNoPartialFile()
    {
        var before = PracticeHistory.Encode([Entry("a", 1)]);
        File.WriteAllText(HistoryPath, before);
        File.WriteAllText(HistoryPath + ".0123.partial", "cut short");
        using var store = new HistoryStore(HistoryPath);
        Assert.Single((await store.LoadAsync()).Entries);
        Assert.False(File.Exists(HistoryPath + ".0123.partial"));

        File.SetAttributes(HistoryPath, FileAttributes.ReadOnly); // the move over it fails
        await Assert.ThrowsAnyAsync<UnauthorizedAccessException>(() => store.UpdateAsync(l => PracticeHistory.Add(l, Entry("b", 2))));

        Assert.Equal(before, File.ReadAllText(HistoryPath));
        Assert.Equal(["history.json"], Directory.EnumerateFiles(_dir).Select(Path.GetFileName));
        File.SetAttributes(HistoryPath, FileAttributes.Normal);
        Assert.Equal(["a"], (await store.LoadAsync()).Entries.Select(e => e.Id));
    }
}
