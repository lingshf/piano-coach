using System.Text.Json.Nodes;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Every bundled piece in fixtures/library/catalog.json (D12) loads and matches its catalog entry.</summary>
public class LibraryCatalogTests
{
    private static readonly JsonNode Catalog =
        JsonNode.Parse(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "library", "catalog.json")))!;

    public static TheoryData<string> BundledIds() =>
        [.. Catalog["pieces"]!.AsArray().Where(p => (string)p!["source"]! == "bundled").Select(p => (string)p!["id"]!)];

    internal static JsonNode Piece(string id) => Catalog["pieces"]!.AsArray().Single(p => (string)p!["id"]! == id)!;

    internal static string Xml(string id) => File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, (string)Piece(id)["file"]!));

    [Fact]
    public void CatalogHasSixLevelsAndBilingualTitles()
    {
        Assert.Equal([1, 2, 3, 4, 5, 6], Catalog["levels"]!.AsArray().Select(l => (int)l!["level"]!));
        foreach (var p in Catalog["pieces"]!.AsArray())
        {
            Assert.False(string.IsNullOrWhiteSpace((string?)p!["title"]!["zh"]));
            Assert.False(string.IsNullOrWhiteSpace((string?)p["title"]!["en"]));
        }
    }

    [Theory]
    [MemberData(nameof(BundledIds))]
    public void BundledPieceLoadsAndMatchesCatalog(string id)
    {
        var piece = Piece(id);
        var score = PerformanceScore.TryParse(Xml(id));
        Assert.NotNull(score);
        Assert.Equal((int)piece["measures"]!, score.Measures.Count);
        Assert.Equal((double)piece["tempo"]!, score.Tempo, 6);
        Assert.NotEmpty(score.Events(Hands.Both));
    }
}
