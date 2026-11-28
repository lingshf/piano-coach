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
    /// <summary>
    /// The app's input wiring without WinUI: the same <see cref="InputConnections{TDevice, TLink}"/> and
    /// <see cref="FakePianoLink"/> the app uses, and the app's rule of grading a note only if its connection is still
    /// current. With <see cref="Queued"/>, notes wait in a queue like the UI dispatcher until <see cref="Drain"/>.
    /// </summary>
    private sealed class Rig : IDisposable
    {
        private readonly Queue<(int Connection, NoteMessage Note)> _queue = new();
        private Task _playing = Task.CompletedTask;

        public Rig(PracticeSession session)
        {
            Session = session;
            Input.NoteReceived += (connection, note) =>
            {
                lock (_queue)
                {
                    _queue.Enqueue((connection, note));
                }
                if (!Queued)
                {
                    Drain();
                }
            };
            Input.ConnectionLost += device =>
            {
                lock (Lost)
                {
                    Lost.Add(device);
                }
            };
        }

        public InputConnections<string, FakePianoLink> Input { get; } = new();
        public PracticeSession Session { get; }
        public List<GradeResult> Results { get; } = [];
        public List<string> Lost { get; } = [];
        public bool Queued { get; set; }
        public long Now { get; private set; }

        public FakePiano Piano(IReadOnlyList<FakeStep> script) => new(script, (ms, _) =>
        {
            Now += ms;
            return Task.CompletedTask;
        });

        /// <summary>Connects <paramref name="piano"/> as the app does and lets it play its script to the end.</summary>
        public async Task<FakePianoLink> ConnectAndPlayAsync(string name, FakePiano piano)
        {
            Assert.True(await Input.ConnectAsync(name, attempt => new FakePianoLink(piano, attempt), _ => Task.CompletedTask, link => _playing = link.Start()));
            var link = Input.ConnectedLink!;
            await _playing;
            return link;
        }

        /// <summary>Grades queued notes like MainWindow.OnMidiNote: notes from a connection that is no longer current are dropped.</summary>
        public void Drain()
        {
            while (true)
            {
                (int Connection, NoteMessage Note) item;
                lock (_queue)
                {
                    if (!_queue.TryDequeue(out item))
                    {
                        return;
                    }
                }
                if (Input.IsCurrent(item.Connection) && item.Note.IsPlayedNote)
                {
                    Results.Add(Session.Play(item.Note.Pitch, Now));
                }
            }
        }

        public void Dispose() => Input.Dispose();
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

        using var rig = new Rig(session);
        await rig.ConnectAndPlayAsync("fake", rig.Piano(script));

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
        using var rig = new Rig(session);

        var link = await rig.ConnectAndPlayAsync("fake-drops", rig.Piano(FakePiano.PlayThrough(chords, passes: 3, wrongAtEvent: 1, wrongPitch: 30, loseAtEnd: true)));

        var report = session.Report(rig.Now);
        Assert.True(report.GoalReached);
        Assert.Equal([new PassSummary(1, false), new PassSummary(0, true), new PassSummary(0, true)], report.Passes);
        var wrong = Assert.Single(report.WrongNotes);
        Assert.Equal((1, 1, 30), (wrong.Pass, wrong.Event, wrong.Played));
        Assert.Equal(["fake-drops"], rig.Lost);
        Assert.Null(rig.Input.Connected);

        // A device callback still in flight after the loss is ignored, and a second loss report is not raised again.
        var graded = rig.Results.Count;
        link.Attempt.Emit([0x90, (byte)chords[0][0], 80]);
        link.Attempt.Lost();
        Assert.Equal(graded, rig.Results.Count);
        Assert.Single(rig.Lost);
        Assert.Throws<OperationCanceledException>(link.Attempt.EnsureCurrent);
    }

    [Fact]
    public async Task AfterReconnectingTheSamePianoOnlyNotesOfTheNewConnectionAreGraded()
    {
        var session = new PracticeSession([new PracticeEvent(1, 1, [60]), new PracticeEvent(1, 2, [62])]);
        using var rig = new Rig(session) { Queued = true };
        var piano = rig.Piano([new FakeStep(10, FakeStepKind.NoteOn, 60, 80), new FakeStep(10, FakeStepKind.NoteOff, 60)]);

        var first = await rig.ConnectAndPlayAsync("fake", piano); // its note waits in the queue, not yet graded
        var second = await rig.ConnectAndPlayAsync("fake", piano); // the same piano again: the first link is closed
        first.Attempt.Emit([0x90, 62, 80]); // a late callback of the first connection
        rig.Drain();

        Assert.NotEqual(first.Attempt.Connection, second.Attempt.Connection);
        Assert.Equal([GradeResult.EventCompleted], rig.Results); // only the replayed note of the second connection
        Assert.Equal(1, session.Report(rig.Now).CompletedEvents);
        Assert.Empty(rig.Lost);

        rig.Input.Disconnect();
        second.Attempt.Emit([0x90, 62, 80]);
        rig.Drain();
        Assert.Single(rig.Results);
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
