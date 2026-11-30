using System.Text.Json.Nodes;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>Pieces from a local checkout of the private lingshf/scores repo (docs/ux.md Library), read in place.</summary>
public sealed class PrivateLibraryTests : IDisposable
{
    private static readonly string SharedPath = Path.Combine(FixtureTests.FixturesDir, "library", "catalog.json");
    private static readonly Catalog Shared = Catalog.Load(SharedPath);
    private readonly string _root = Directory.CreateTempSubdirectory("pc-private-").FullName;

    public void Dispose() => Directory.Delete(_root, true);

    private static JsonObject Entry(string id, string file, string source = "private") => new()
    {
        ["id"] = id,
        ["title"] = new JsonObject { ["zh"] = "天空之城", ["en"] = "Castle in the Sky", ["pinyin"] = "tian kong zhi cheng" },
        ["composer"] = new JsonObject { ["zh"] = "久石让", ["en"] = "Joe Hisaishi", ["pinyin"] = "jiu shi rang" },
        ["level"] = 3,
        ["tags"] = new JsonArray("modern", "japan"),
        ["key"] = "A minor",
        ["metre"] = "4/4",
        ["tempo"] = 80,
        ["measures"] = 4,
        ["durationSeconds"] = 12,
        ["source"] = source,
        ["file"] = file,
        ["licence"] = new JsonObject { ["name"] = "All rights reserved (personal copy)", ["url"] = "" },
        ["attribution"] = "Joe Hisaishi, Castle in the Sky · personal copy",
    };

    /// <summary>Writes a private catalog with the shared levels and tags and <paramref name="pieces"/>.</summary>
    private void Write(params JsonObject[] pieces)
    {
        var catalog = JsonNode.Parse(File.ReadAllText(SharedPath))!.AsObject();
        catalog["pieces"] = new JsonArray(pieces);
        File.WriteAllText(Path.Combine(_root, PrivateLibrary.CatalogFile), catalog.ToJsonString());
        Directory.CreateDirectory(Path.Combine(_root, "scores"));
        File.Copy(Path.Combine(FixtureTests.FixturesDir, "scores", "twinkle.musicxml"), Path.Combine(_root, "scores", "castle-in-the-sky.musicxml"));
    }

    [Fact]
    public void PrivatePiecesWithAFileJoinTheLibraryUnderTheirFullPath()
    {
        Write(Entry("castle-in-the-sky", "scores/castle-in-the-sky.musicxml"), Entry("not-copied-yet", "scores/not-copied-yet.musicxml"));

        var piece = Assert.Single(PrivateLibrary.Load(_root, Shared));

        Assert.Equal("castle-in-the-sky", piece.Id);
        Assert.Equal(Path.Combine(_root, "scores", "castle-in-the-sky.musicxml"), piece.File);
        Assert.Equal(["castle-in-the-sky"], LibraryBrowse.Apply(Shared, [.. Shared.Pieces, piece], new LibraryFilter(Query: "tkzc")).Select(p => p.Id));
        Assert.Equal([piece], LibraryBrowse.Apply(Shared, [piece], new LibraryFilter(Level: 3)));
    }

    [Theory]
    [InlineData("castle-in-the-sky", "scores/castle-in-the-sky.musicxml", "bundled")]
    [InlineData("jasmine-flower", "scores/castle-in-the-sky.musicxml", "private")]
    [InlineData("castle-in-the-sky", "../outside.musicxml", "private")]
    public void APieceThatIsNotPrivateReusesAnIdOrLeavesTheCheckoutIsRefused(string id, string file, string source)
    {
        Write(Entry(id, file, source));

        Assert.Throws<InvalidDataException>(() => PrivateLibrary.Load(_root, Shared));
    }

    [Fact]
    public void ACatalogWithOtherTagsIsRefused()
    {
        Write();
        var path = Path.Combine(_root, PrivateLibrary.CatalogFile);
        var catalog = JsonNode.Parse(File.ReadAllText(path))!;
        catalog["tags"]!["skill"]!["values"]!.AsObject().Remove("pedal");
        File.WriteAllText(path, catalog.ToJsonString());

        Assert.Throws<InvalidDataException>(() => PrivateLibrary.Load(_root, Shared));
    }

    [Fact]
    public void TheCheckoutIsTheConfiguredFolderOrAScoresFolderBesideAParent()
    {
        var app = Directory.CreateDirectory(Path.Combine(_root, "piano-coach", "apps", "windows", "bin")).FullName;
        Assert.Null(PrivateLibrary.Find(null, app));

        var scores = Directory.CreateDirectory(Path.Combine(_root, "scores")).FullName;
        File.WriteAllText(Path.Combine(scores, PrivateLibrary.CatalogFile), "{}");

        Assert.Equal(scores, PrivateLibrary.Find(null, app));
        Assert.Equal(Path.Combine(_root, "elsewhere"), PrivateLibrary.Find(Path.Combine(_root, "elsewhere"), app));
    }
}
