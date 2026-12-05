using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>R11 tempo ladder, against fixtures/ladder.</summary>
public sealed class LadderTests
{
    private static readonly string File = Path.Combine(FixtureTests.FixturesDir, "ladder", "ladder.json");

    private static JsonNode Root() => JsonNode.Parse(System.IO.File.ReadAllText(File))!;

    private static JsonArray Cases() => Root()["cases"]!.AsArray();

    public static TheoryData<string> CaseIds() => [.. Cases().Select(c => c!["id"]!.GetValue<string>())];

    [Fact]
    public void TheStepsAreTheSpecsFractions()
    {
        var steps = Root()["steps"]!.AsArray().Select(s => s!.GetValue<int>()).ToArray();
        Assert.Equal(steps, Enumerable.Range(1, TempoLadder.StepCount).Select(s => TempoLadder.PercentOf(100, s)));
    }

    [Theory]
    [MemberData(nameof(CaseIds))]
    public void Fixture(string id)
    {
        var c = Cases().Single(x => x!["id"]!.GetValue<string>() == id)!;
        var expected = c["expected"]!;
        var ladder = new TempoLadder(c["target"]!.GetValue<int>());
        var passes = c["passes"]!.AsArray();
        var want = expected["passes"]!.AsArray();
        Assert.Equal(want.Count, passes.Count);
        for (var i = 0; i < passes.Count; i++)
        {
            var w = want[i]!;
            Assert.Equal((w["step"]!.GetValue<int>(), w["percent"]!.GetValue<int>()), (ladder.Step, ladder.Percent));
            var clean = TempoLadder.IsClean(passes[i]!["wrongNotes"]!.GetValue<int>(), passes[i]!["missed"]!.GetValue<int>());
            Assert.Equal(w["clean"]!.GetValue<bool>(), clean);
            var move = ladder.Record(clean);
            Assert.Equal(w["move"]!.GetValue<string>(), move.ToString().ToLowerInvariant());
        }

        Assert.Equal(expected["finished"]!.GetValue<bool>(), ladder.Finished);
        var record = ladder.ToRecord()!;
        var l = expected["ladder"]!;
        Assert.Equal(l["target"]!.GetValue<int>(), record.Target);
        Assert.Equal(
            l["steps"]!.AsArray().Select(s => new LadderStep(s!["step"]!.GetValue<int>(), s["percent"]!.GetValue<int>(), s["passes"]!.GetValue<int>(), s["cleanPasses"]!.GetValue<int>())),
            record.Steps);
        Assert.Equal(l["reached"]?.GetValue<int>(), record.Reached);
        Assert.Equal(l["complete"]!.GetValue<bool>(), record.Complete);
        if (l["endStep"] is { } end)
        {
            Assert.Equal(end.GetValue<int>(), record.EndStep);
        }
    }

    [Fact]
    public void ASessionStartsOnTheSavedStepAndCountsFromZero()
    {
        var ladder = new TempoLadder(80, startStep: 3);
        Assert.Equal((3, 64), (ladder.Step, ladder.Percent));
        Assert.Equal(LadderMove.Stay, ladder.Record(false));
        Assert.Equal(LadderMove.Down, ladder.Record(false));
        Assert.Equal(2, ladder.ToRecord()!.EndStep);
        Assert.Null(new TempoLadder(80).ToRecord());
    }

    private static readonly DateTimeOffset T0 = new(2026, 12, 1, 10, 0, 0, TimeSpan.Zero);

    private static HistoryEntry Saved(string id, int endStep, int minutes, string scoreId = "s") =>
        new(id, scoreId, "S", PracticeMode.Tempo, "Both", null, null, 80, 2, 0, false, 0, 0, null, 1000, T0.AddMinutes(minutes),
            Ladder: new LadderRecord(80, [new LadderStep(endStep, 64, 2, 0)], null, false, endStep));

    [Fact]
    public void APendingSaveCountsUntilItIsSettledThenOnlyTheHistory()
    {
        var store = new object();
        var ends = new LadderEnds();
        var entry = Saved("a", 2, 1);
        ends.Saving(store, entry);
        Assert.Equal(2, ends.StartStep(store, "s", [])); // restart before the save is written
        Assert.Equal(1, ends.StartStep(new object(), "s", [])); // another profile
        Assert.Equal(1, ends.StartStep(store, "t", [])); // another piece

        ends.Settled(store, entry);
        Assert.Equal(2, ends.StartStep(store, "s", [entry])); // written and re-read
        Assert.Equal(1, ends.StartStep(store, "s", [])); // cleared
    }

    [Fact]
    public void DeletingTheLatestSessionFallsBackToTheOlderOne()
    {
        var store = new object();
        var ends = new LadderEnds();
        var older = Saved("old", 4, 1);
        var latest = Saved("new", 2, 5);
        ends.Saving(store, latest);
        ends.Settled(store, latest);
        Assert.Equal(2, ends.StartStep(store, "s", [older, latest]));
        Assert.Equal(4, ends.StartStep(store, "s", [older]));
    }

    [Fact]
    public void AFailedSaveNoLongerCountsAndAnOlderSettleKeepsTheNewerPendingOne()
    {
        var store = new object();
        var ends = new LadderEnds();
        var older = Saved("old", 4, 1);
        var failed = Saved("f", 2, 5);
        ends.Saving(store, failed);
        ends.Settled(store, failed);
        Assert.Equal(4, ends.StartStep(store, "s", [older]));

        var first = Saved("1", 3, 6);
        var second = Saved("2", 5, 7);
        ends.Saving(store, first);
        ends.Saving(store, second);
        ends.Settled(store, first);
        Assert.Equal(5, ends.StartStep(store, "s", [older, first]));
    }
}
