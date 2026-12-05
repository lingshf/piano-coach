using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>R12 practise in chunks, against fixtures/chunks.</summary>
public sealed class ChunksTests
{
    private static readonly string File = Path.Combine(FixtureTests.FixturesDir, "chunks", "chunks.json");

    private static JsonArray Cases() => JsonNode.Parse(System.IO.File.ReadAllText(File))!["cases"]!.AsArray();

    public static TheoryData<string> CaseIds() => [.. Cases().Select(c => c!["id"]!.GetValue<string>())];

    private static int I(JsonNode? n) => n!.GetValue<int>();

    /// <summary>Plays one pass of the current step with <paramref name="wrongNotes"/> wrong notes on its first event.</summary>
    private static GradeResult PlayPass(PracticeSession s, int wrongNotes, ref long t)
    {
        for (var w = 0; w < wrongNotes; w++)
        {
            Assert.Equal(GradeResult.Wrong, s.Play(1, t++));
        }

        var result = GradeResult.Ignored;
        var pass = s.Pass;
        while (s.Pass == pass && !s.Finished)
        {
            foreach (var p in s.CurrentEvent.Pitches)
            {
                result = s.Play(p, t++);
            }
        }

        return result;
    }

    [Theory]
    [MemberData(nameof(CaseIds))]
    public void Fixture(string id)
    {
        var c = Cases().Single(x => x!["id"]!.GetValue<string>() == id)!;
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, c["score"]!.GetValue<string>())))!;
        var events = MistakeHotspotsTests.Events(score, c["hands"]!.GetValue<string>());
        var section = c["section"] is { } sec ? new Section(I(sec["from"]), I(sec["to"])) : null;
        var expected = c["expected"]!;

        var s = new PracticeSession(events, section, I(c["goal"]), chunked: true);
        Assert.Equal(I(expected["sectionEvents"]), s.Events.Count);
        Assert.Equal(I(expected["playedMeasures"]), Chunks.PlayedMeasures(s.Events).Count);
        Assert.Equal(
            expected["chunks"]!.AsArray().Select(k => new Chunk(I(k!["firstEvent"]), I(k["lastEvent"]), I(k["from"]), I(k["to"]))),
            Chunks.Of(s.Events));
        var steps = expected["steps"]!.AsArray();
        Assert.Equal(
            steps.Select(k => new ChunkStep(I(k!["step"]), I(k["firstChunk"]), I(k["lastChunk"]), I(k["firstEvent"]), I(k["lastEvent"]), I(k["from"]), I(k["to"]))),
            s.ChunkSteps!);
        Assert.Equal(steps.Select(k => I(k!["needed"])), s.ChunkSteps!.Select(k => Chunks.Needed(k.Step, s.ChunkSteps!.Count, s.Goal)));

        var passes = c["passes"]!.AsArray();
        var want = expected["passes"]!.AsArray();
        Assert.Equal(want.Count, passes.Count);
        long t = 0;
        for (var k = 0; k < passes.Count; k++)
        {
            Assert.False(s.Finished);
            var step = s.Step!.Step;
            Assert.Equal(s.Step.FirstEvent, s.CurrentIndex);
            // "Pass N" counts the passes of the current step from 1.
            Assert.Equal(Enumerable.Range(0, k).Count(j => I(want[j]!["step"]) == step) + 1, s.StepPass);
            var result = PlayPass(s, I(passes[k]!["wrongNotes"]), ref t);
            var move = result switch
            {
                GradeResult.GoalReached => "goalReached",
                GradeResult.PassLimitReached => "passLimitReached",
                _ => s.Step!.Step != step ? "next" : "stay",
            };
            Assert.Equal(
                (I(want[k]!["step"]), want[k]!["clean"]!.GetValue<bool>(), want[k]!["move"]!.GetValue<string>()),
                (step, s.Report(t).Passes[^1].Clean, move));
        }

        Assert.True(s.Finished);
        Assert.Equal(expected["result"]!.GetValue<string>(), s.GoalReached ? "goalReached" : "passLimitReached");
        var record = expected["record"]!;
        Assert.Equal(
            new ChunksRecord(
                [.. record["steps"]!.AsArray().Select(k => new ChunkStepRecord(I(k!["step"]), I(k["from"]), I(k["to"]), I(k["passes"]), I(k["cleanPasses"])))],
                record["completed"]!.GetValue<bool>()),
            s.ChunksRecord()!,
            ChunksRecordComparer.Instance);
    }

    [Fact]
    public void RestartReturnsToStepOneAndTheCursorToItsStart()
    {
        var events = Enumerable.Range(1, 4).Select(m => new PracticeEvent(m, 1, [60 + m], m * 4)).ToArray();
        var s = new PracticeSession(events, goal: 2, chunked: true);
        long t = 0;
        PlayPass(s, 0, ref t);
        PlayPass(s, 0, ref t);
        Assert.Equal(2, s.Step!.Step);
        Assert.Equal(2, s.CurrentIndex);
        Assert.Equal((3, 1), (s.Pass, s.StepPass));

        s.Restart();
        Assert.Equal((1, 0, 0, 1), (s.Step!.Step, s.CurrentIndex, s.Streak, s.StepPass));
        Assert.Equal([new ChunkStepRecord(1, 1, 2, 0, 0)], s.ChunksRecord()!.Steps);
    }

    [Fact]
    public void AChunkedSessionKeepsItsGoal()
    {
        // M0 #163 R1: R12.6 applies a goal change to the next start, so the running steps keep the goal they started with.
        var events = Enumerable.Range(1, 4).Select(m => new PracticeEvent(m, 1, [60 + m], m * 4)).ToArray();
        var s = new PracticeSession(events, goal: 3, chunked: true);
        s.Play(61, 0);
        Assert.Throws<InvalidOperationException>(() => s.SetGoal(1));
        Assert.Equal((3, 2), (s.Goal, s.Needed));
    }

    [Fact]
    public void WithoutChunksTheSessionHasNoSteps()
    {
        var s = new PracticeSession([new PracticeEvent(1, 1, [60], 0)]);
        Assert.Null(s.ChunkSteps);
        Assert.Null(s.ChunksRecord());
    }

    private sealed class ChunksRecordComparer : IEqualityComparer<ChunksRecord>
    {
        public static readonly ChunksRecordComparer Instance = new();

        public bool Equals(ChunksRecord? x, ChunksRecord? y) =>
            x is not null && y is not null && x.Completed == y.Completed && x.Steps.SequenceEqual(y.Steps);

        public int GetHashCode(ChunksRecord obj) => obj.Completed.GetHashCode();
    }
}
