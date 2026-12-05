using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>R13 hands in turn, against fixtures/hands.</summary>
public sealed class HandsInTurnTests
{
    private static readonly string File = Path.Combine(FixtureTests.FixturesDir, "hands", "hands.json");

    private static JsonArray Cases() => JsonNode.Parse(System.IO.File.ReadAllText(File))!["cases"]!.AsArray();

    public static TheoryData<string> CaseIds() => [.. Cases().Select(c => c!["id"]!.GetValue<string>())];

    private static int I(JsonNode? n) => n!.GetValue<int>();

    /// <summary>Plays one pass of the current stage with <paramref name="wrongNotes"/> wrong notes on its first event.</summary>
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

    private static PracticeSession Session(JsonNode score, Section? section, int goal) =>
        PracticeSession.InTurn(MistakeHotspotsTests.Events(score, "both"), MistakeHotspotsTests.Events(score, "right"),
            MistakeHotspotsTests.Events(score, "left"), section, goal);

    [Theory]
    [MemberData(nameof(CaseIds))]
    public void Fixture(string id)
    {
        var c = Cases().Single(x => x!["id"]!.GetValue<string>() == id)!;
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, c["score"]!.GetValue<string>())))!;
        var section = c["section"] is { } sec ? new Section(I(sec["from"]), I(sec["to"])) : null;
        var expected = c["expected"]!;

        var s = Session(score, section, I(c["goal"]));
        var stages = s.HandStages!;
        Assert.Equal(
            expected["stages"]!.AsArray().Select(k => (I(k!["stage"]), k["hands"]!.GetValue<string>(), I(k["firstEvent"]), I(k["lastEvent"]), I(k["events"]), I(k["needed"]))),
            stages.Select(k => (k.Stage, k.Hands, k.FirstEvent, k.LastEvent, k.Events.Count, Chunks.Needed(k.Stage, stages.Count, s.Goal))));

        var passes = c["passes"]!.AsArray();
        var want = expected["passes"]!.AsArray();
        Assert.Equal(want.Count, passes.Count);
        long t = 0;
        for (var k = 0; k < passes.Count; k++)
        {
            Assert.False(s.Finished);
            var stage = s.Stage!;
            Assert.Equal((0, stage.Events), (s.CurrentIndex, s.Events));
            // R13.6: "Pass N" counts the passes of the current stage from 1.
            Assert.Equal(Enumerable.Range(0, k).Count(j => I(want[j]!["stage"]) == stage.Stage) + 1, s.StepPass);
            var result = PlayPass(s, I(passes[k]!["wrongNotes"]), ref t);
            var move = result switch
            {
                GradeResult.GoalReached => "goalReached",
                GradeResult.PassLimitReached => "passLimitReached",
                _ => s.Stage!.Stage != stage.Stage ? "next" : "stay",
            };
            Assert.Equal(
                (I(want[k]!["stage"]), want[k]!["clean"]!.GetValue<bool>(), want[k]!["move"]!.GetValue<string>()),
                (stage.Stage, s.Report(t).Passes[^1].Clean, move));
        }

        Assert.True(s.Finished);
        Assert.Equal(expected["result"]!.GetValue<string>(), s.GoalReached ? "goalReached" : "passLimitReached");
        var record = expected["record"]!;
        var saved = s.HandsRecord()!;
        Assert.Equal(record["completed"]!.GetValue<bool>(), saved.Completed);
        Assert.Equal(
            record["stages"]!.AsArray().Select(k => new HandStageRecord(I(k!["stage"]), k["hands"]!.GetValue<string>(), I(k["passes"]), I(k["cleanPasses"]))),
            saved.Stages);

        // R13.7: the report counts the both-hands section's events and every pass of every stage.
        var report = s.Report(t);
        Assert.Equal(stages[^1].Events.Count, report.TotalEvents);
        Assert.Equal(passes.Count, report.Passes.Count);
    }

    [Fact]
    public void RestartReturnsToTheRightHandStage()
    {
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "expected", "twinkle.expected-events.json")))!;
        var s = Session(score, new Section(1, 4), 1);
        long t = 0;
        PlayPass(s, 0, ref t);
        Assert.Equal((HandsInTurn.Left, 2, 1), (s.Stage!.Hands, s.Pass, s.StepPass));

        s.Restart();
        Assert.Equal((HandsInTurn.Right, 0, 0, 1), (s.Stage!.Hands, s.CurrentIndex, s.Streak, s.StepPass));
        Assert.Same(s.HandStages![0].Events, s.Events);
        Assert.Equal([new HandStageRecord(1, HandsInTurn.Right, 0, 0)], s.HandsRecord()!.Stages);
    }

    [Fact]
    public void AHandsInTurnSessionKeepsItsGoal()
    {
        // R13.5: a goal change applies to the next start, so the running stages keep the goal they started with.
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "expected", "twinkle.expected-events.json")))!;
        var s = Session(score, new Section(1, 4), 3);
        Assert.Throws<InvalidOperationException>(() => s.SetGoal(1));
        Assert.Equal((3, 2), (s.Goal, s.Needed));
    }
}
