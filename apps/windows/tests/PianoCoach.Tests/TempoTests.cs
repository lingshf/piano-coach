using System.Text.Json.Nodes;
using PianoCoach.Input;
using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Tempo mode (R6) against fixtures/tempo.</summary>
public class TempoTests
{
    public static TheoryData<string> TempoFiles() =>
        [.. Directory.GetFiles(Path.Combine(FixtureTests.FixturesDir, "tempo"), "*.json").Select(p => Path.GetFileName(p))];

    internal static TempoSession FromFixture(JsonNode fx) => new(
        [.. fx["expected"]!.AsArray().Select(e => new PracticeEvent(
            e!["measure"]!.GetValue<int>(), e["beat"]!.GetValue<double>(),
            [.. e["pitches"]!.AsArray().Select(p => p!.GetValue<int>())], e["quarter"]!.GetValue<double>()))],
        null, fx["markedBpm"]!.GetValue<double>(), fx["tempoPercent"]!.GetValue<int>(), fx["countInBeats"]!.GetValue<int>());

    [Theory]
    [MemberData(nameof(TempoFiles))]
    public void TempoMatchesFixture(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "tempo", file)))!;
        var session = FromFixture(fx);
        var step = 0;
        foreach (var input in fx["input"]!.AsArray())
        {
            var t = input!["t"]!.GetValue<long>();
            var type = input["type"]!.GetValue<string>();
            var where = $"{file} input[{step++}] t={t}";
            switch (type)
            {
                case "start": session.Start(t); continue;
                case "pause": session.Pause(t); continue;
                case "resume": session.Resume(t); continue;
            }
            var pitch = (byte)input["pitch"]!.GetValue<int>();
            var bytes = type == "on"
                ? new byte[] { 0x90, pitch, (byte)input["velocity"]!.GetValue<int>() }
                : new byte[] { 0x80, pitch, 0 };
            var note = MidiParser.ParseMidi1(bytes)!.Value;
            var got = note.IsPlayedNote ? Name(session.Play(note.Pitch, t)) : "ignored";
            Assert.True(input["result"]!.GetValue<string>() == got, $"{where}: got {got}, want {input["result"]}");
        }

        AssertReport(fx["report"]!, session.Report(fx["reportAt"]!.GetValue<long>()), file);
    }

    private static string Name<T>(T value) where T : Enum => char.ToLowerInvariant(value.ToString()[0]) + value.ToString()[1..];

    private static void Near(double want, double got, string what) => Assert.True(Math.Abs(want - got) < 1e-6, $"{what}: got {got}, want {want}");

    internal static void AssertReport(JsonNode want, TempoReport got, string file)
    {
        Assert.Equal(want["totalEvents"]!.GetValue<int>(), got.TotalEvents);
        Assert.Equal(want["completedEvents"]!.GetValue<int>(), got.CompletedEvents);
        Assert.Equal(want["firstTryEvents"]!.GetValue<int>(), got.FirstTryEvents);
        Near(want["accuracy"]!.GetValue<double>(), got.Accuracy, $"{file} accuracy");
        Assert.Equal(want["wrongNoteCount"]!.GetValue<int>(), got.WrongNoteCount);
        Near(want["elapsedMs"]!.GetValue<double>(), got.ElapsedMs, $"{file} elapsedMs");
        Assert.Equal(want["finished"]!.GetValue<bool>(), got.Finished);

        var grades = want["grades"]!.AsArray();
        Assert.Equal(grades.Count, got.Grades.Count);
        for (var i = 0; i < grades.Count; i++)
        {
            var w = grades[i]!;
            var g = got.Grades[i];
            var where = $"{file} grades[{i}]";
            Assert.True(w["event"]!.GetValue<int>() == g.Event, $"{where} event");
            Assert.True(w["measure"]!.GetValue<int>() == g.Measure, $"{where} measure");
            Assert.True(w["beat"]!.GetValue<double>() == g.Beat, $"{where} beat");
            Assert.True(w["grade"]!.GetValue<string>() == Name(g.Grade), $"{where} grade {g.Grade}");
            if (w["offsetMs"] is { } offset)
            {
                Near(offset.GetValue<double>(), g.OffsetMs ?? double.NaN, $"{where} offsetMs");
            }
            else
            {
                Assert.Null(g.OffsetMs);
            }
        }

        var t = want["timing"]!;
        Assert.Equal(t["onTime"]!.GetValue<int>(), got.Timing.OnTime);
        Assert.Equal(t["early"]!.GetValue<int>(), got.Timing.Early);
        Assert.Equal(t["late"]!.GetValue<int>(), got.Timing.Late);
        Assert.Equal(t["missed"]!.GetValue<int>(), got.Timing.Missed);
        Near(t["meanOffsetMs"]!.GetValue<double>(), got.Timing.MeanOffsetMs, $"{file} meanOffsetMs");
        Near(t["meanAbsOffsetMs"]!.GetValue<double>(), got.Timing.MeanAbsOffsetMs, $"{file} meanAbsOffsetMs");

        var wrong = want["wrongNotes"]!.AsArray();
        Assert.Equal(wrong.Count, got.WrongNotes.Count);
        for (var i = 0; i < wrong.Count; i++)
        {
            var w = wrong[i]!;
            var g = got.WrongNotes[i];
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

    [Fact]
    public void TempoIsClampedAndTheCountInComesFromTheFirstMeasure()
    {
        var events = new PracticeEvent[] { new(2, 1, [60], 4), new(2, 2, [62], 5), new(3, 1, [64], 8) };
        var slow = new TempoSession(events, new Section(2, 3), 100, 10, TempoSession.DefaultCountIn(4));
        Assert.Equal(50, slow.TempoPercent);
        Assert.Equal(1200, slow.BeatMs, 6);
        Assert.Equal(4 * 1200, slow.Due(0), 6); // the section's first event comes right after the count-in
        Assert.Equal(5 * 1200, slow.Due(1), 6);
        Assert.Equal(120, new TempoSession(events, null, 100, 500, 3).TempoPercent);
        Assert.Equal(3, TempoSession.DefaultCountIn(3));   // 3/4
        Assert.Equal(3, TempoSession.DefaultCountIn(2.5)); // 5/8
        Assert.Equal(1, TempoSession.DefaultCountIn(0));
        Assert.Throws<ArgumentException>(() => new TempoSession(events, new Section(7, 8), 100, 100, 4));
    }

    [Fact]
    public async Task FakePianoPlaysAScoreInTempoWithEachKindOfGrade()
    {
        var timeline = FixtureTests.LoadTimeline("minuet-in-g");
        var events = timeline.ExpectedEvents(Hands.Both).Select(e => new PracticeEvent(e.Measure, e.Beat, e.Pitches, e.Quarter)).ToList();
        var section = new Section(1, 4);
        var session = new TempoSession(events, section, timeline.Tempo, 80, TempoSession.DefaultCountIn(timeline.MeasureQuarters(1)));
        Assert.Equal(3, session.CountInBeats); // the minuet is in 3/4
        var n = session.Events.Count;
        var script = FakePiano.InTempo(
            [.. Enumerable.Range(0, n).Select(session.Due)], [.. session.Events.Select(e => e.Pitches)], wrongPitch: 30, loseAtEnd: true);
        long now = 0;
        var lost = false;
        var piano = new FakePiano(script, (ms, _) =>
        {
            now += ms;
            return Task.CompletedTask;
        });
        piano.MessageSent += bytes =>
        {
            if (MidiParser.ParseMidi1(bytes) is { IsPlayedNote: true } note)
            {
                session.Play(note.Pitch, now);
            }
        };
        piano.ConnectionLost += () => lost = true;

        session.Start(0);
        await piano.PlayAsync(CancellationToken.None);

        var report = session.Report(now);
        Assert.True(lost);
        Assert.True(report.Finished);
        Assert.Equal(new[] { TempoGrade.OnTime, TempoGrade.OnTime, TempoGrade.Early, TempoGrade.Late, TempoGrade.Missed },
            report.Grades.Take(5).Select(g => g.Grade));
        Assert.Equal((n - 3, 1, 1, 1), (report.Timing.OnTime, report.Timing.Early, report.Timing.Late, report.Timing.Missed));
        Assert.Equal(-FakePiano.TempoOffsetMs, report.Grades[2].OffsetMs!.Value, 1.0); // steps are whole milliseconds
        Assert.Equal(FakePiano.TempoOffsetMs, report.Grades[3].OffsetMs!.Value, 1.0);
        Assert.Equal((1, 1, 30), (report.WrongNoteCount, report.WrongNotes[0].Event, report.WrongNotes[0].Played));
        Assert.Equal(n - 1, report.CompletedEvents);
        Assert.Equal(n - 2, report.FirstTryEvents);
    }
}
