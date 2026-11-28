using System.Text.Json.Nodes;
using PianoCoach.Input;
using PianoCoach.Playback;
using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>
/// End to end without hardware: a <see cref="FakePiano"/> sends raw MIDI through the same parser and connection gate the
/// app uses, into Practice; the demo is mirrored to the fake piano; a dropped connection is reported once and later
/// notes are not graded. Time is virtual, so these run instantly.
/// </summary>
public class FakePianoTests
{
    /// <summary>The app's wiring around one connection, without WinUI: gate check, MIDI parse, grade, report loss.</summary>
    private sealed class Rig
    {
        public readonly ConnectionGate Gate = new();
        public readonly List<GradeResult> Results = [];
        public int Lost;
        public long Now;

        public async Task PlayAsync(FakePiano piano, PracticeSession session)
        {
            var connection = Gate.Connect();
            piano.MessageSent += bytes =>
            {
                if (Gate.IsCurrent(connection) && MidiParser.ParseMidi1(bytes) is { IsPlayedNote: true } note)
                {
                    Results.Add(session.Play(note.Pitch, Now));
                }
            };
            piano.ConnectionLost += () =>
            {
                if (Gate.Lose(connection))
                {
                    Lost++;
                }
            };
            await piano.PlayAsync(CancellationToken.None);
        }

        public FakePiano Piano(IReadOnlyList<FakeStep> script) => new(script, (ms, _) =>
        {
            Now += ms;
            return Task.CompletedTask;
        });
    }

    /// <summary>Practice fixtures without pause/resume, which are UI commands rather than something a piano sends.</summary>
    public static TheoryData<string> PianoOnlyPracticeFiles() =>
        [.. Directory.GetFiles(Path.Combine(FixtureTests.FixturesDir, "practice"), "*.json").Select(Path.GetFileName).OfType<string>()
            .Where(f => !File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "practice", f)).Contains("\"pause\"", StringComparison.Ordinal))];

    [Theory]
    [MemberData(nameof(PianoOnlyPracticeFiles))]
    public async Task FakePianoPlaysThePracticeFixtures(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "practice", file)))!;
        var events = fx["expected"]!.AsArray().Select(e => new PracticeEvent(
            e!["measure"]!.GetValue<int>(), e["beat"]!.GetValue<double>(),
            [.. e["pitches"]!.AsArray().Select(p => p!.GetValue<int>())])).ToList();
        var section = fx["section"] is { } s ? new Section(s["from"]!.GetValue<int>(), s["to"]!.GetValue<int>()) : null;
        var session = new PracticeSession(events, section, fx["goal"]?.GetValue<int>() ?? PracticeSession.DefaultGoal);
        var inputs = fx["input"]!.AsArray();
        var script = new List<FakeStep>();
        long last = 0;
        foreach (var input in inputs)
        {
            var t = input!["t"]!.GetValue<long>();
            var pitch = input["pitch"]!.GetValue<int>();
            script.Add(input["type"]!.GetValue<string>() == "on"
                ? new FakeStep((int)(t - last), FakeStepKind.NoteOn, pitch, input["velocity"]!.GetValue<int>())
                : new FakeStep((int)(t - last), FakeStepKind.NoteOff, pitch));
            last = t;
        }

        var rig = new Rig();
        await rig.PlayAsync(rig.Piano(script), session);

        var want = inputs.Select(i => i!["result"]?.GetValue<string>()).OfType<string>();
        Assert.Equal(want, rig.Results.Select(r => char.ToLowerInvariant(r.ToString()[0]) + r.ToString()[1..]));
        FixtureTests.AssertReport(fx["report"]!, session.Report(fx["reportAt"]!.GetValue<long>()), file);
    }

    [Fact]
    public async Task FakePianoPractisesAScoreWithChordsAndAWrongNoteThenDropsTheConnection()
    {
        var events = FixtureTests.LoadTimeline("minuet-in-g").ExpectedEvents(Hands.Both);
        var session = new PracticeSession([.. events.Select(e => new PracticeEvent(e.Measure, e.Beat, e.Pitches))], goal: 2);
        var chords = session.Events.Select(e => e.Pitches).ToList();
        Assert.Contains(chords, c => c.Count > 1);
        var rig = new Rig();
        var script = FakePiano.PlayThrough(chords, passes: 3, wrongAtEvent: 1, wrongPitch: 30, loseAtEnd: true)
            .Append(new FakeStep(100, FakeStepKind.NoteOn, chords[0][0], 80)).ToList();

        await rig.PlayAsync(rig.Piano(script), session);

        var report = session.Report(rig.Now);
        Assert.True(report.GoalReached);
        Assert.Equal([new PassSummary(1, false), new PassSummary(0, true), new PassSummary(0, true)], report.Passes);
        var wrong = Assert.Single(report.WrongNotes);
        Assert.Equal((1, 1, 30), (wrong.Pass, wrong.Event, wrong.Played));
        Assert.Equal(1, rig.Lost);
        Assert.Equal(GradeResult.GoalReached, rig.Results[^1]); // the note after the drop was not graded
    }

    [Fact]
    public async Task DemoIsMirroredToTheFakePiano()
    {
        var piano = new FakePiano([]);
        var synth = new List<string>();
        var plan = new DemoPlan([new PlaybackNote(0, 30, 60, 1, ["a"]), new PlaybackNote(10, 40, 64, 2, ["b"])]);
        using var output = new MirroredDemoOutput(new RecordingOutput(synth), () => new FakePianoDemoOutput(piano));
        using var player = new DemoPlayer(() => Task.FromResult<IDemoOutput>(output), a => a());
        var stopped = new TaskCompletionSource();
        player.Stopped += () => stopped.TrySetResult();

        Assert.True(await player.StartAsync(plan));
        await stopped.Task.WaitAsync(TimeSpan.FromSeconds(10));

        Assert.Equal(["on 60", "on 64", "off 60", "off 64"], synth);
        Assert.Equal([[0x90, 60, 90], [0x90, 64, 90], [0x80, 60, 0], [0x80, 64, 0]], piano.Received);
    }

    [Fact]
    public void DemoIsNotMirroredWithoutAFakePiano()
    {
        var synth = new List<string>();
        using var output = new MirroredDemoOutput(new RecordingOutput(synth), () => null);
        output.NoteOn(60);
        output.NoteOff(60);
        Assert.Equal(["on 60", "off 60"], synth);
    }

    private sealed class RecordingOutput(List<string> log) : IDemoOutput
    {
        public void NoteOn(int pitch)
        {
            lock (log)
            {
                log.Add($"on {pitch}");
            }
        }

        public void NoteOff(int pitch)
        {
            lock (log)
            {
                log.Add($"off {pitch}");
            }
        }
    }
}
