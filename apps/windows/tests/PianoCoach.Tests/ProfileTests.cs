using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>W16: local profiles with their own history, the default profile for the history from before, stars and practice days.</summary>
public sealed class ProfileTests : IDisposable
{
    private static readonly DateTimeOffset T0 = new(2026, 11, 25, 18, 0, 0, TimeSpan.Zero); // a Wednesday
    private readonly string _dir = Directory.CreateTempSubdirectory("pianocoach-profiles-").FullName;

    public void Dispose() => Directory.Delete(_dir, true);

    private static HistoryEntry Entry(string id, double accuracy = 1, string score = "bundled:a.musicxml", int days = 0, int passes = 1, long ms = 60_000) =>
        new(id, score, "A", PracticeMode.Wait, "Both", null, 1, null, passes, passes, true, accuracy, 0, null, ms, T0.AddDays(days));
    [Fact]
    public void TheProgressSummarisesOneProfilesHistory()
    {
        var today = DateOnly.FromDateTime(T0.UtcDateTime);
        var b = "bundled:b.musicxml";
        var history = new[]
        {
            Entry("a1", 0.81, days: -3, ms: 120_000),
            Entry("a2", 0.96, days: -1, ms: 60_000),
            Entry("a3", 0.5, days: 0, ms: 30_000),
            Entry("b1", 0.7, score: b, days: 0, ms: 90_000) with { ScoreTitle = "B", FinishedAt = T0.AddMinutes(5) },
            Entry("b0", 1, score: b, days: -2, passes: 0),
        };

        var s = ProfileProgress.Summarize(history, today, TimeZoneInfo.Utc);

        Assert.Equal(5, s.Sessions);
        Assert.Equal(TimeSpan.FromSeconds(360), s.Total);
        Assert.Equal(TimeSpan.FromSeconds(120), s.Today);
        Assert.Equal((3, 4), (s.DaysThisWeek, s.Streak)); // streak Sunday the 22nd to Wednesday; the week starts on Monday
        Assert.Equal("B 1 2, A 3 3", string.Join(", ", s.Scores.Select(x => $"{x.Title} {x.BestStars} {x.Sessions}")));
        Assert.Equal(4, s.Stars); // a session without a finished pass earns none
        Assert.Equal("b1 a3 a2 b0 a1", string.Join(' ', s.Recent.Select(e => e.Id)));
    }

    [Fact]
    public void TheProgressOfANewProfileIsEmptyAndRecentIsCapped()
    {
        var today = DateOnly.FromDateTime(T0.UtcDateTime);
        var empty = ProfileProgress.Summarize([], today, TimeZoneInfo.Utc);
        Assert.Equal((0, 0, 0, 0), (empty.Sessions, empty.Stars, empty.Streak, empty.Scores.Count));
        Assert.Empty(empty.Recent);

        var many = Enumerable.Range(0, 15).Select(i => Entry($"e{i:00}", days: -i)).ToList();
        var s = ProfileProgress.Summarize(many, today, TimeZoneInfo.Utc);
        Assert.Equal(ProfileProgress.RecentCount, s.Recent.Count);
        Assert.Equal("e00", s.Recent[0].Id);
        Assert.Equal(15, s.Streak);
    }

    [Fact]
    public async Task TheOldHistoryMovesIntoTheDefaultProfile()
    {
        using (var old = new HistoryStore(Path.Combine(_dir, "history.json")))
        {
            await old.UpdateAsync(l => PracticeHistory.Add(l, Entry("e1")));
        }

        using var store = new ProfileStore(_dir);
        var state = await store.LoadAsync();

        Assert.True(state.Migrated);
        var me = Assert.Single(state.Profiles);
        Assert.Equal((Profiles.DefaultId, Profiles.DefaultGoalMinutes), (me.Id, me.DailyGoalMinutes));
        using var history = new HistoryStore(store.HistoryPath(me));
        Assert.Equal("e1", Assert.Single((await history.LoadAsync()).Entries).Id);
        Assert.False(File.Exists(store.LegacyHistoryPath));
        Assert.True(File.Exists(store.LegacyHistoryPath + ".migrated"));

        var again = await store.LoadAsync();
        Assert.False(again.Migrated);
        Assert.Equal(state.Profiles, again.Profiles);
    }

    [Fact]
    public async Task AMigrationCutShortBeforeTheListIsWrittenRunsAgainWithoutLosingSessions()
    {
        using (var old = new HistoryStore(Path.Combine(_dir, "history.json")))
        {
            await old.UpdateAsync(l => PracticeHistory.Add(l, Entry("e1")));
        }

        File.WriteAllText(Path.Combine(_dir, "history-default.json"), "half a copy");
        using var store = new ProfileStore(_dir);
        var me = Assert.Single((await store.LoadAsync()).Profiles);

        using var history = new HistoryStore(store.HistoryPath(me));
        Assert.Equal("e1", Assert.Single((await history.LoadAsync()).Entries).Id);
    }

    [Fact]
    public async Task AFreshInstallStartsWithOneDefaultProfile()
    {
        using var store = new ProfileStore(Path.Combine(_dir, "not-made-yet"));
        var state = await store.LoadAsync();

        Assert.False(state.Migrated);
        Assert.Equal(Profiles.DefaultName, Assert.Single(state.Profiles).Name);
    }

    /// <summary>D11: there are no kid or parent modes; a profiles file from before keeps its players, goals and histories and its old fields are ignored.</summary>
    [Fact]
    public async Task AProfilesFileWithKidModeAndHiddenLevelsStillLoads()
    {
        File.WriteAllText(Path.Combine(_dir, "profiles.json"), """
            {"version":1,"profiles":[
              {"id":"default","name":"Me","avatar":"🙂","mode":"Adult","dailyGoalMinutes":20},
              {"id":"abc123","name":"Mia","avatar":"🐰","mode":"Kid","dailyGoalMinutes":10,"hiddenLevels":[2,5]}]}
            """);
        using (var h = new HistoryStore(Path.Combine(_dir, "history-abc123.json")))
        {
            await h.UpdateAsync(l => PracticeHistory.Add(l, Entry("m1")));
        }

        using var store = new ProfileStore(_dir);
        var state = await store.LoadAsync();

        Assert.Null(state.SetAsideAs);
        Assert.Equal([new Profile("default", "Me", "🙂", 20), new Profile("abc123", "Mia", "🐰", 10)], state.Profiles);
        using var history = new HistoryStore(store.HistoryPath(state.Profiles[1]));
        Assert.Equal("m1", Assert.Single((await history.LoadAsync()).Entries).Id);

        await store.ChangeAsync("abc123", "Mimi", "🐼");
        var saved = File.ReadAllText(store.FilePath);
        Assert.DoesNotContain("mode", saved, StringComparison.Ordinal);
        Assert.DoesNotContain("hiddenLevels", saved, StringComparison.Ordinal);
        using var again = new ProfileStore(_dir);
        Assert.Equal(new Profile("abc123", "Mimi", "🐼", 10), (await again.LoadAsync()).Profiles[1]);
    }

    [Fact]
    public async Task ProfilesAreCreatedRenamedAndDeletedWithTheirHistory()
    {
        using var store = new ProfileStore(_dir);
        await store.LoadAsync();

        var mia = (await store.CreateAsync("  Mia ", "🐰")).Profiles[^1];
        Assert.Equal(("Mia", Profiles.DefaultGoalMinutes), (mia.Name, mia.DailyGoalMinutes));

        var renamed = (await store.ChangeAsync(mia.Id, "Mimi", "🐼")).Profiles.Single(p => p.Id == mia.Id);
        Assert.Equal(("Mimi", "🐼", Profiles.DefaultGoalMinutes), (renamed.Name, renamed.Avatar, renamed.DailyGoalMinutes));

        using (var h = new HistoryStore(store.HistoryPath(mia)))
        {
            await h.UpdateAsync(l => PracticeHistory.Add(l, Entry("k1")));
        }

        var left = await store.DeleteAsync(mia.Id);
        Assert.DoesNotContain(left.Profiles, p => p.Id == mia.Id);
        Assert.False(File.Exists(store.HistoryPath(mia)));
        using var reopened = new ProfileStore(_dir);
        Assert.Equal(left.Profiles, (await reopened.LoadAsync()).Profiles);
    }

    [Fact]
    public async Task AProfileWhoseHistoryCannotBeDeletedStays()
    {
        using var profiles = new ProfileStore(_dir);
        await profiles.LoadAsync();
        var mia = (await profiles.CreateAsync("Mia", "🐱")).Profiles[^1];
        var path = profiles.HistoryPath(mia);
        using var history = new HistoryStore(path);
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("kept")));
        using (new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.Read))
        {
            await Assert.ThrowsAnyAsync<IOException>(() => profiles.DeleteAsync(mia.Id));
        }

        Assert.Contains((await profiles.LoadAsync()).Profiles, p => p.Id == mia.Id);
        Assert.Equal("kept", Assert.Single((await history.LoadAsync()).Entries).Id);
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("after")));
    }

    [Fact]
    public async Task ASaveRunningDuringADeleteFinishesFirstAndLaterSavesAreRefused()
    {
        using var profiles = new ProfileStore(_dir);
        await profiles.LoadAsync();
        var mia = (await profiles.CreateAsync("Mia", "🐱")).Profiles[^1];
        var path = profiles.HistoryPath(mia);
        using var history = new HistoryStore(path);
        var entered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        using var release = new ManualResetEventSlim();
        var saving = history.UpdateAsync(list =>
        {
            entered.SetResult();
            release.Wait(TimeSpan.FromSeconds(8));
            return PracticeHistory.Add(list, Entry("running"));
        });
        await entered.Task;
        var deleting = profiles.DeleteAsync(mia.Id);
        await Task.Delay(500);
        Assert.False(deleting.IsCompleted);
        release.Set();
        await saving;
        await deleting;

        Assert.False(File.Exists(path));
        await Assert.ThrowsAsync<IOException>(() => history.UpdateAsync(list => PracticeHistory.Add(list, Entry("late"))));
        Assert.False(File.Exists(path));
        Assert.Empty((await history.LoadAsync()).Entries);
    }

    [Fact]
    public async Task TheMigrationWaitsForASaveToTheOldHistoryAndRetiresIt()
    {
        using var legacy = new HistoryStore(Path.Combine(_dir, "history.json"));
        await legacy.UpdateAsync(list => PracticeHistory.Add(list, Entry("first")));
        var entered = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        using var release = new ManualResetEventSlim();
        var saving = legacy.UpdateAsync(list =>
        {
            entered.SetResult();
            release.Wait(TimeSpan.FromSeconds(8));
            return PracticeHistory.Add(list, Entry("running"));
        });
        await entered.Task;
        using var profiles = new ProfileStore(_dir);
        var migrating = profiles.LoadAsync();
        await Task.Delay(500);
        Assert.False(migrating.IsCompleted);
        release.Set();
        await saving;
        var me = Assert.Single((await migrating).Profiles);

        using var current = new HistoryStore(profiles.HistoryPath(me));
        Assert.Equal(["first", "running"], (await current.LoadAsync()).Entries.Select(e => e.Id).Order(StringComparer.Ordinal));
        await Assert.ThrowsAsync<IOException>(() => legacy.UpdateAsync(list => PracticeHistory.Add(list, Entry("late"))));
    }

    [Fact]
    public async Task ADeleteWhoseRetirementFailsChangesNothing()
    {
        using var profiles = new ProfileStore(_dir);
        await profiles.LoadAsync();
        var mia = (await profiles.CreateAsync("Mia", "🐱")).Profiles[^1];
        var path = profiles.HistoryPath(mia);
        using var history = new HistoryStore(path);
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("kept")));
        Directory.CreateDirectory(path + ".retired"); // the marker cannot be written

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => profiles.DeleteAsync(mia.Id));

        Assert.Contains((await profiles.LoadAsync()).Profiles, p => p.Id == mia.Id);
        Assert.False(File.Exists(path + ".deleting"));
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("after")));
        Assert.Equal(["after", "kept"], (await history.LoadAsync()).Entries.Select(e => e.Id).Order(StringComparer.Ordinal));
    }

    [Fact]
    public async Task ADeleteCutShortBeforeTheListIsWrittenIsUndoneOnTheNextLoad()
    {
        Profile mia;
        string path;
        using (var profiles = new ProfileStore(_dir))
        {
            await profiles.LoadAsync();
            mia = (await profiles.CreateAsync("Mia", "🐱")).Profiles[^1];
            path = profiles.HistoryPath(mia);
        }

        using var history = new HistoryStore(path);
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("kept")));
        File.WriteAllBytes(path + ".retired", []); // the app stopped after retiring and moving the history
        File.Move(path, path + ".deleting");

        using var reopened = new ProfileStore(_dir);
        Assert.Contains((await reopened.LoadAsync()).Profiles, p => p.Id == mia.Id);
        await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("after")));
        Assert.Equal(["after", "kept"], (await history.LoadAsync()).Entries.Select(e => e.Id).Order(StringComparer.Ordinal));
        Assert.False(File.Exists(path + ".deleting"));
    }

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task WithAnUnreadableListAnUnfinishedDeleteIsUndoneButACommittedOneStaysDeleted(bool committed)
    {
        Profile mia;
        string path;
        using (var profiles = new ProfileStore(_dir))
        {
            await profiles.LoadAsync();
            mia = (await profiles.CreateAsync("Mia", "🐱")).Profiles[^1];
            path = profiles.HistoryPath(mia);
            using var history = new HistoryStore(path);
            await history.UpdateAsync(list => PracticeHistory.Add(list, Entry("kept")));
            File.WriteAllBytes(path + ".retired", []);
            File.Move(path, path + ".deleting");
            if (committed)
            {
                File.WriteAllBytes(path + ".deleted", []); // the list was written; only removing the copy failed
            }

            File.WriteAllText(profiles.FilePath, "{ not json");
        }

        using var reopened = new ProfileStore(_dir);
        var state = await reopened.LoadAsync();
        Assert.NotNull(state.SetAsideAs);
        Assert.Equal(!committed, state.Profiles.Any(p => p.Id == mia.Id));
        Assert.Equal(!committed, File.Exists(path));
        Assert.Equal(committed, File.Exists(path + ".retired"));
        if (!committed)
        {
            using var history = new HistoryStore(path);
            Assert.Equal("kept", Assert.Single((await history.LoadAsync()).Entries).Id);
        }
    }

    [Fact]
    public async Task AMigrationWhoseRetirementFailsIsNotDoneAndRunsAgainWithLaterSessions()
    {
        var path = Path.Combine(_dir, "history.json");
        using var legacy = new HistoryStore(path);
        await legacy.UpdateAsync(list => PracticeHistory.Add(list, Entry("first")));
        Directory.CreateDirectory(path + ".retired");
        using var profiles = new ProfileStore(_dir);

        await Assert.ThrowsAsync<UnauthorizedAccessException>(() => profiles.LoadAsync());
        Assert.False(File.Exists(profiles.FilePath));
        Directory.Delete(path + ".retired");
        await legacy.UpdateAsync(list => PracticeHistory.Add(list, Entry("late")));

        var state = await profiles.LoadAsync();
        Assert.True(state.Migrated);
        using var current = new HistoryStore(profiles.HistoryPath(Assert.Single(state.Profiles)));
        Assert.Equal(["first", "late"], (await current.LoadAsync()).Entries.Select(e => e.Id).Order(StringComparer.Ordinal));
        await Assert.ThrowsAsync<IOException>(() => legacy.UpdateAsync(list => PracticeHistory.Add(list, Entry("later"))));
    }

    [Theory]
    [InlineData("", "🐱")]
    [InlineData("   ", "🐱")]
    [InlineData("A name that is far too long", "🐱")]
    [InlineData("me", "🐱")]
    [InlineData("Leo", "X")]
    public async Task InvalidOrDuplicateProfilesAreRefused(string name, string avatar)
    {
        using var store = new ProfileStore(_dir);
        await store.LoadAsync();

        await Assert.ThrowsAsync<ArgumentException>(() => store.CreateAsync(name, avatar));
        Assert.Single((await store.LoadAsync()).Profiles);
    }

    [Fact]
    public async Task AtMostSixProfilesAndNeverNone()
    {
        using var store = new ProfileStore(_dir);
        var state = await store.LoadAsync();
        for (var i = 2; i <= Profiles.MaxProfiles; i++)
        {
            state = await store.CreateAsync($"P{i}", "🐱");
        }

        await Assert.ThrowsAsync<ArgumentException>(() => store.CreateAsync("P7", "🐱"));
        foreach (var p in state.Profiles.Skip(1))
        {
            state = await store.DeleteAsync(p.Id);
        }

        await Assert.ThrowsAsync<ArgumentException>(() => store.DeleteAsync(state.Profiles[0].Id));
    }
    [Fact]
    public async Task EachProfileSeesOnlyItsOwnHistory()
    {
        using var store = new ProfileStore(_dir);
        await store.LoadAsync();
        var state = await store.CreateAsync("Mia", "🐱");
        var (me, mia) = (state.Profiles[0], state.Profiles[1]);

        using (var h = new HistoryStore(store.HistoryPath(mia)))
        {
            await h.UpdateAsync(l => PracticeHistory.Add(l, Entry("k1", 0.97)));
        }

        using var mine = new HistoryStore(store.HistoryPath(me));
        var entries = (await mine.LoadAsync()).Entries;
        Assert.Empty(entries);
        Assert.Equal(0, Stars.Best(entries, "bundled:a.musicxml"));
    }

    [Fact]
    public async Task AnUnreadableProfileListIsKeptAsideAndItsHistoriesStillHaveProfiles()
    {
        using var store = new ProfileStore(_dir);
        await store.LoadAsync();
        var mia = (await store.CreateAsync("Mia", "🐱")).Profiles[1];
        using (var h = new HistoryStore(store.HistoryPath(mia)))
        {
            await h.UpdateAsync(l => PracticeHistory.Add(l, Entry("k1")));
        }

        File.WriteAllText(store.FilePath, "{ not json");
        var state = await store.LoadAsync();

        Assert.Equal("profiles.json.unreadable", state.SetAsideAs);
        Assert.Contains(state.Profiles, p => p.Id == mia.Id);
        Assert.Equal("{ not json", File.ReadAllText(store.FilePath + ".unreadable"));
    }

    [Theory]
    [InlineData(0.599, 0)]
    [InlineData(0.6, 1)]
    [InlineData(0.799, 1)]
    [InlineData(0.8, 2)]
    [InlineData(0.949, 2)]
    [InlineData(0.59999, 0)]
    [InlineData(0.79999, 1)]
    [InlineData(0.94999, 2)]
    [InlineData(0.95, 3)]
    [InlineData(1.0, 3)]
    public void StarsFollowTheAccuracyThresholds(double accuracy, int stars) => Assert.Equal(stars, Stars.For(accuracy));

    public static TheoryData<string> StarCases() =>
        [.. System.Text.Json.JsonDocument.Parse(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "stars", "stars.json")))
            .RootElement.GetProperty("cases").EnumerateArray().Select(c => c.GetProperty("name").GetString()!)];

    [Theory]
    [MemberData(nameof(StarCases))]
    public void StarsMatchTheFixture(string name)
    {
        using var doc = System.Text.Json.JsonDocument.Parse(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "stars", "stars.json")));
        var c = doc.RootElement.GetProperty("cases").EnumerateArray().Single(c => c.GetProperty("name").GetString() == name);
        var mode = c.GetProperty("mode").GetString() == "wait" ? PracticeMode.Wait : PracticeMode.Tempo;
        var passes = c.TryGetProperty("passes", out var p) ? p.GetInt32() : 1;
        var finished = !c.TryGetProperty("finished", out var f) || f.GetBoolean();
        Assert.Equal(c.GetProperty("stars").GetInt32(), Stars.For(mode, c.GetProperty("totalEvents").GetInt32(),
            c.GetProperty("completedEvents").GetInt32(), c.GetProperty("firstTryEvents").GetInt32(), passes, finished));
    }

    [Fact]
    public void StarsOfASavedTempoRunCountItsMissedEvents()
    {
        // 9 of 9 played on the first try, 1 of 10 missed: the R6.8 accuracy is 100% but R9 gives 90%, 2 stars.
        var tempo = new HistoryEntry("t", "s", "S", PracticeMode.Tempo, "Both", null, null, 100, 1, 1, false, 1, 0,
            new TimingCounts(9, 0, 0, 1), 1000, T0, TotalEvents: 10, CompletedEvents: 9, FirstTryEvents: 9);
        Assert.Equal(2, Stars.For(tempo));
        Assert.True(PracticeHistory.IsValid(tempo));
        Assert.Equal(2, Stars.For(tempo with { TotalEvents = null, CompletedEvents = null, FirstTryEvents = null })); // saved before the counts
        Assert.False(PracticeHistory.IsValid(tempo with { FirstTryEvents = 10 }));
    }

    // M0 #53 R1: valid legacy timing counts can sum past Int32; 2e9 of 2.4e9 on the first try is 83%, 2 stars.
    [Fact]
    public void StarsOfALegacyTempoRunWithHugeCountsDoNotOverflow()
    {
        var legacy = new HistoryEntry("t", "s", "S", PracticeMode.Tempo, "Both", null, null, 100, 1, 1, false, 1, 0,
            new TimingCounts(2_000_000_000, 0, 0, 400_000_000), 1000, T0);
        var back = Assert.Single(PracticeHistory.Decode(PracticeHistory.Encode([legacy])));
        Assert.True(PracticeHistory.IsValid(back));
        Assert.Null(back.TotalEvents);
        Assert.Equal(2, Stars.For(back));
    }

    [Fact]
    public void StarsKeepTheBestFinishedPracticePerScore()
    {
        Assert.Equal(1, Stars.For(19.0 * 0.6 / 19.0));
        Assert.Equal(3, Stars.For(19.0 / 20.0));
        HistoryEntry[] history = [Entry("a", 0.7), Entry("b", 0.96), Entry("c", 1, "bundled:b.musicxml"), Entry("d", 1, passes: 0)];

        Assert.Equal(3, Stars.Best(history, "bundled:a.musicxml"));
        Assert.Equal(3, Stars.Best(history, "bundled:b.musicxml"));
        Assert.Equal(0, Stars.For(history[3]));
        Assert.Equal(0, Stars.Best(history, "bundled:c.musicxml"));
        Assert.Equal("★★☆", Stars.Text(2));
    }

    [Fact]
    public void PracticeDaysGiveTheDailyMinutesStreakAndWeek()
    {
        var utc = TimeZoneInfo.Utc;
        var today = DateOnly.FromDateTime(T0.UtcDateTime);
        HistoryEntry[] history = [Entry("a", ms: 300_000), Entry("b", ms: 240_000), Entry("c", days: -1), Entry("d", days: -2), Entry("e", days: -4)];

        Assert.Equal(TimeSpan.FromMinutes(9), PracticeDays.PractisedOn(history, today, utc));
        Assert.Equal(3, PracticeDays.Streak(history, today, utc));
        Assert.Equal(2, PracticeDays.Streak(history[2..], today, utc)); // not yet today: yesterday's streak still counts
        Assert.Equal(0, PracticeDays.Streak(history[4..], today, utc));
        Assert.Equal([true, true, true, false, false, false, false], PracticeDays.Week(history, today, utc)); // Mon..Sun; Sat -4 is last week
    }
}
