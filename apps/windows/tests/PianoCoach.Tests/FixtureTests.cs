using System.Text.Json;
using System.Text.Json.Nodes;
using PianoCoach.Input;
using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>The shared cross-platform contract (D6): every file under repo-root fixtures/.</summary>
public class FixtureTests
{
    internal static readonly string FixturesDir = FindFixtures();

    private static string FindFixtures()
    {
        for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
        {
            var candidate = Path.Combine(dir.FullName, "fixtures");
            if (Directory.Exists(Path.Combine(candidate, "practice")))
            {
                return candidate;
            }
        }
        throw new DirectoryNotFoundException("fixtures/ not found above " + AppContext.BaseDirectory);
    }

    public static TheoryData<string> Scores() =>
        [.. Directory.GetFiles(Path.Combine(FindFixtures(), "scores"), "*.musicxml").Select(p => Path.GetFileNameWithoutExtension(p))];

    public static TheoryData<string> PracticeFiles() =>
        [.. Directory.GetFiles(Path.Combine(FindFixtures(), "practice"), "*.json").Select(p => Path.GetFileName(p))];

    internal static ScoreTimeline LoadTimeline(string name)
    {
        var dir = Path.Combine(FixturesDir, "verovio");
        var pitches = JsonSerializer.Deserialize<Dictionary<string, int>>(File.ReadAllText(Path.Combine(dir, name + ".pitches.json")))!;
        return ScoreTimeline.Parse(
            File.ReadAllText(Path.Combine(dir, name + ".timemap.json")),
            File.ReadAllText(Path.Combine(dir, name + ".mei")),
            id => pitches[id]);
    }

    [Theory]
    [MemberData(nameof(Scores))]
    public void ExpectedEventsMatchFixture(string name)
    {
        var timeline = LoadTimeline(name);
        var expected = JsonNode.Parse(File.ReadAllText(Path.Combine(FixturesDir, "expected", name + ".expected-events.json")))!;

        Assert.Equal(expected["tempo"]!.GetValue<double>(), timeline.Tempo);
        foreach (var (key, hands) in new[] { ("both", Hands.Both), ("right", Hands.Right), ("left", Hands.Left) })
        {
            var want = expected[key]!.AsArray();
            var got = timeline.ExpectedEvents(hands);
            Assert.True(want.Count == got.Count, $"{name}/{key}: {got.Count} events, want {want.Count}");
            for (var i = 0; i < want.Count; i++)
            {
                var w = want[i]!;
                var g = got[i];
                var where = $"{name}/{key}[{i}]";
                Assert.True(w["quarter"]!.GetValue<double>() == g.Quarter, $"{where} quarter {g.Quarter}");
                Assert.True(w["measure"]!.GetValue<int>() == g.Measure, $"{where} measure {g.Measure}");
                Assert.True(w["beat"]!.GetValue<double>() == g.Beat, $"{where} beat {g.Beat}");
                Assert.Equal(w["pitches"]!.AsArray().Select(p => p!.GetValue<int>()), g.Pitches);
                Assert.True(g.NoteIds.Count >= g.Pitches.Count, $"{where} note ids");
            }
        }
    }

    [Theory]
    [MemberData(nameof(PracticeFiles))]
    public void PracticeMatchesFixture(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(FixturesDir, "practice", file)))!;
        var events = fx["expected"]!.AsArray().Select(e => new PracticeEvent(
            e!["measure"]!.GetValue<int>(), e["beat"]!.GetValue<double>(),
            [.. e["pitches"]!.AsArray().Select(p => p!.GetValue<int>())])).ToList();
        var section = fx["section"] is { } s ? new Section(s["from"]!.GetValue<int>(), s["to"]!.GetValue<int>()) : null;
        var session = new PracticeSession(events, section, fx["goal"]?.GetValue<int>() ?? PracticeSession.DefaultGoal);

        var step = 0;
        foreach (var input in fx["input"]!.AsArray())
        {
            var t = input!["t"]!.GetValue<long>();
            var type = input["type"]!.GetValue<string>();
            var where = $"{file} input[{step++}] t={t}";
            switch (type)
            {
                case "pause": session.Pause(t); continue;
                case "resume": session.Resume(t); continue;
            }
            var pitch = (byte)input["pitch"]!.GetValue<int>();
            var bytes = type == "on"
                ? new byte[] { 0x90, pitch, (byte)input["velocity"]!.GetValue<int>() }
                : new byte[] { 0x80, pitch, 0 };
            var note = MidiParser.ParseMidi1(bytes)!.Value;
            var wantResult = input["result"]?.GetValue<string>();
            if (!note.IsPlayedNote)
            {
                Assert.True(wantResult is null, $"{where}: not a played note but fixture expects {wantResult}");
                continue;
            }
            var got = session.Play(note.Pitch, t);
            Assert.True(wantResult == ToJsonName(got), $"{where}: got {ToJsonName(got)}, want {wantResult}");
        }

        AssertReport(fx["report"]!, session.Report(fx["reportAt"]!.GetValue<long>()), file);
    }

    private static string ToJsonName(GradeResult r) => char.ToLowerInvariant(r.ToString()[0]) + r.ToString()[1..];

    public static TheoryData<string> InputFiles() =>
        [.. Directory.GetFiles(Path.Combine(FindFixtures(), "input"), "*.json").Select(p => Path.GetFileName(p))];

    [Theory]
    [MemberData(nameof(InputFiles))]
    public void ConnectionGateMatchesFixture(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(FixturesDir, "input", file)))!;
        var gate = new ConnectionGate();
        var current = 0;
        var step = 0;
        foreach (var s in fx["steps"]!.AsArray())
        {
            var where = $"{file} steps[{step++}]";
            switch (s!["op"]!.GetValue<string>())
            {
                case "connect":
                    current = gate.Connect();
                    break;
                case "disconnect":
                    gate.Close();
                    break;
                case "lost":
                    Assert.True(gate.Lose(current), $"{where}: lost a connection that was not current");
                    break;
                case "note":
                    var want = s["delivered"]!.GetValue<bool>();
                    Assert.True(want == gate.IsCurrent(s["connection"]!.GetValue<int>()), $"{where}: delivered should be {want}");
                    break;
                default:
                    Assert.Fail($"{where}: unknown op");
                    break;
            }
        }
    }

    internal static void AssertReport(JsonNode want, PracticeReport got, string file)
    {
        Assert.Equal(want["totalEvents"]!.GetValue<int>(), got.TotalEvents);
        Assert.Equal(want["completedEvents"]!.GetValue<int>(), got.CompletedEvents);
        Assert.Equal(want["firstTryEvents"]!.GetValue<int>(), got.FirstTryEvents);
        Assert.True(Math.Abs(want["accuracy"]!.GetValue<double>() - got.Accuracy) < 1e-6, $"{file} accuracy {got.Accuracy}");
        Assert.Equal(want["wrongNoteCount"]!.GetValue<int>(), got.WrongNoteCount);
        Assert.Equal(want["elapsedMs"]!.GetValue<long>(), got.ElapsedMs);
        Assert.Equal(want["streak"]!.GetValue<int>(), got.Streak);
        Assert.Equal(want["goalReached"]!.GetValue<bool>(), got.GoalReached);
        Assert.Equal(want["finished"]!.GetValue<bool>(), got.Finished);
        Assert.Equal(
            want["passes"]!.AsArray().Select(p => new PassSummary(p!["wrongNotes"]!.GetValue<int>(), p["clean"]!.GetValue<bool>())),
            got.Passes);
        var wrong = want["wrongNotes"]!.AsArray();
        Assert.Equal(wrong.Count, got.WrongNotes.Count);
        for (var i = 0; i < wrong.Count; i++)
        {
            var w = wrong[i]!;
            var g = got.WrongNotes[i];
            Assert.Equal(w["pass"]!.GetValue<int>(), g.Pass);
            Assert.Equal(w["event"]!.GetValue<int>(), g.Event);
            Assert.Equal(w["measure"]!.GetValue<int>(), g.Measure);
            Assert.Equal(w["beat"]!.GetValue<double>(), g.Beat);
            Assert.Equal(w["expected"]!.AsArray().Select(p => p!.GetValue<int>()), g.Expected);
            Assert.Equal(w["played"]!.GetValue<int>(), g.Played);
        }
        Assert.Equal(
            want["measureErrors"]!.AsArray().Select(m => new MeasureErrors(m!["measure"]!.GetValue<int>(), m["errors"]!.GetValue<int>())),
            got.MeasureErrors);
    }
}
