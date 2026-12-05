using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>R10 mistake hotspots and "Practise these measures", against fixtures/hotspots and a few edge cases.</summary>
public sealed class MistakeHotspotsTests
{
    private static readonly string File = Path.Combine(FixtureTests.FixturesDir, "hotspots", "hotspots.json");

    private static readonly HistoryEntry Entry =
        new("a", "s", "S", PracticeMode.Wait, "Both", null, 3, null, 3, 3, true, 1, 0, null, 1000, DateTimeOffset.UnixEpoch);

    private static MeasureMistakes[] M(params (int Measure, int Count)[] m) => [.. m.Select(x => new MeasureMistakes(x.Measure, x.Count))];

    private static JsonArray Cases() => JsonNode.Parse(System.IO.File.ReadAllText(File))!["cases"]!.AsArray();

    public static TheoryData<string> CaseIds() => [.. Cases().Select(c => c!["id"]!.GetValue<string>())];

    private static MeasureMistakes[] Parse(JsonNode? list) =>
        [.. list!.AsArray().Select(m => new MeasureMistakes(m!["measure"]!.GetValue<int>(), m["count"]!.GetValue<int>()))];

    internal static PracticeEvent[] Events(JsonNode score, string hands) =>
        [.. score[hands]!.AsArray().Select(e => new PracticeEvent(
            e!["measure"]!.GetValue<int>(),
            e["beat"]!.GetValue<double>(),
            Ints(e["pitches"]),
            e["quarter"]!.GetValue<double>(),
            e["occurrence"]?.GetValue<int>() ?? 1,
            Ints(e["graces"]),
            Ints(e["ornaments"]),
            e["arpeggio"]?.GetValue<bool>() ?? false))];

    private static int[] Ints(JsonNode? node) => node is null ? [] : [.. node.AsArray().Select(p => p!.GetValue<int>())];

    [Theory]
    [MemberData(nameof(CaseIds))]
    public void Fixture(string id)
    {
        var c = Cases().Single(x => x!["id"]!.GetValue<string>() == id)!;
        var score = JsonNode.Parse(System.IO.File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, c["score"]!.GetValue<string>())))!;
        var sessions = c["sessions"]!.AsArray().Select(s => Entry with { MeasureMistakes = Parse(s) });

        var hotspots = MistakeHotspots.Hotspots(MistakeHotspots.Cumulative(sessions, "s"), Events(score, "both").Select(e => e.Measure));
        Assert.Equal(Parse(c["expected"]!["hotspots"]), hotspots);

        var hands = c["hands"]!.GetValue<string>();
        if (hands != "both" && MistakeHotspots.NeedsBothHands(hotspots, Events(score, hands)))
        {
            hands = "both";
        }

        var events = Events(score, hands);
        var section = MistakeHotspots.Section(hotspots, events);
        if (c["expected"]!["section"] is not { } want)
        {
            Assert.Null(section);
            return;
        }

        Assert.NotNull(section);
        Assert.Equal(want["hands"]!.GetValue<string>(), hands);
        Assert.Equal(
            (want["from"]!.GetValue<int>(), want["fromOccurrence"]!.GetValue<int>(), want["to"]!.GetValue<int>()),
            (section.From, section.FromOccurrence, section.To));
        var selected = section.Select(events);
        Assert.Equal(want["firstEvent"]!.GetValue<int>(), Array.IndexOf(events, selected[0]));
        Assert.Equal(want["lastEvent"]!.GetValue<int>(), Array.IndexOf(events, selected[^1]));
    }

    [Fact]
    public void OfKeepsEveryMeasureWithAMistakeByMeasure() =>
        Assert.Equal(M((3, 1), (8, 2)), MistakeHotspots.Of([new MeasureErrors(8, 2), new MeasureErrors(5, 0), new MeasureErrors(3, 1)]));

    [Fact]
    public void CumulativeSumsOnlyThisPiece()
    {
        var other = Entry with { ScoreId = "t", MeasureMistakes = M((4, 9)) };
        var sum = MistakeHotspots.Cumulative([Entry with { MeasureMistakes = M((4, 1), (6, 2)) }, Entry with { MeasureMistakes = M((4, 2)) }, Entry, other], "s");
        Assert.Equal(M((4, 3), (6, 2)), sum);
    }

    [Fact]
    public void NoHotspotsNoSection() =>
        Assert.Null(MistakeHotspots.Section([], [new PracticeEvent(1, 1, [60], 0, 1, [], [], false)]));
}
