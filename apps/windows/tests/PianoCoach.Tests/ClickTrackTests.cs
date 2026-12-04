using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>R14 count-in and metronome, against fixtures/metronome.</summary>
public sealed class ClickTrackTests
{
    private static readonly string File = Path.Combine(FixtureTests.FixturesDir, "metronome", "metronome.json");

    private static JsonArray Cases() => JsonNode.Parse(System.IO.File.ReadAllText(File))!["cases"]!.AsArray();

    public static TheoryData<string> CaseIds() => [.. Cases().Select(c => c!["id"]!.GetValue<string>())];

    private static double D(JsonNode? n) => n!.GetValue<double>();

    private static void Near(double want, double got, string where) => Assert.True(Math.Abs(want - got) <= 1e-6, $"{where}: got {got}, want {want}");

    [Theory]
    [MemberData(nameof(CaseIds))]
    public void Fixture(string id)
    {
        var c = Cases().Single(x => x!["id"]!.GetValue<string>() == id)!;
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, c["score"]!.GetValue<string>())))!;
        var events = MistakeHotspotsTests.Events(score, c["hands"]!.GetValue<string>());
        var section = c["section"] is { } sec ? new Section(sec["from"]!.GetValue<int>(), sec["to"]!.GetValue<int>()) : null;
        var measures = score["measures"]!.AsArray()
            .Select(m => new PlayedMeasure(m!["measure"]!.GetValue<int>(), m["occurrence"]!.GetValue<int>(), D(m["quarter"]), D(m["length"])))
            .ToList();
        var map = score["tempoMap"]!.AsArray().Select(t => new TempoPoint(D(t!["quarter"]), D(t["bpm"]))).ToList();
        var percent = c["tempoPercent"]!.GetValue<int>();
        var expected = c["expected"]!;

        var plan = ClickTrack.Plan(section is null ? events : section.Select(events), measures, map, map[0].Bpm, percent);
        Assert.Equal(expected["countInBeats"]!.GetValue<int>(), plan.CountInBeats);
        Near(D(expected["beatMs"]), plan.BeatMs, $"{id} beatMs");
        Near(D(expected["firstEventMs"]), plan.FirstEventMs, $"{id} firstEventMs");
        var countIn = expected["countIn"]!.AsArray();
        Assert.Equal(countIn.Count, plan.CountIn.Count);
        for (var i = 0; i < countIn.Count; i++)
        {
            Near(D(countIn[i]!["timeMs"]), plan.CountIn[i].TimeMs, $"{id} countIn[{i}]");
            Assert.Equal(countIn[i]!["accent"]!.GetValue<bool>(), plan.CountIn[i].Accent);
        }

        var clicks = expected["clicks"]!.AsArray();
        Assert.True(clicks.Count == plan.Clicks.Count, $"{id}: {plan.Clicks.Count} clicks, want {clicks.Count}");
        for (var i = 0; i < clicks.Count; i++)
        {
            var w = clicks[i]!;
            var g = plan.Clicks[i];
            Assert.True(w["measure"]!.GetValue<int>() == g.Measure && w["occurrence"]!.GetValue<int>() == g.Occurrence, $"{id} clicks[{i}] = m{g.Measure}/{g.Occurrence}");
            Near(D(w["quarter"]), g.Quarter, $"{id} clicks[{i}].quarter");
            Near(D(w["timeMs"]), g.TimeMs, $"{id} clicks[{i}].timeMs");
            Assert.Equal(w["accent"]!.GetValue<bool>(), g.Accent);
        }

        // The tempo session times its events after the same count-in.
        var tempo = new TempoSession(section is null ? events : section.Select(events), null, map[0].Bpm, percent, plan.CountInBeats, map, minPercent: 1);
        Near(plan.FirstEventMs, tempo.Due(0), $"{id} first due");
    }

    [Theory]
    [InlineData(new[] { 4.0, 4.0 }, 4)] // 4/4
    [InlineData(new[] { 3.0, 3.0 }, 3)] // 3/4
    [InlineData(new[] { 3.0 }, 3)]      // 6/8
    [InlineData(new[] { 1.5, 1.5 }, 2)] // 3/8
    [InlineData(new[] { 1.0, 3.0 }, 3)] // a one-quarter pickup before 3/4
    [InlineData(new[] { 1.0 }, 2)]      // at least 2
    public void CountInIsOneBarOfAtLeastTwoBeats(double[] lengths, int beats)
    {
        var q = 0.0;
        var played = lengths.Select((l, i) => { var m = new PlayedMeasure(i + 1, 1, q, l); q += l; return m; }).ToList();
        Assert.Equal(beats, ClickTrack.CountInBeats(played));
    }
}
