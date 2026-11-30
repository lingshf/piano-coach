using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>The library browser's search, filters, sort and kid shelves (D12, docs/ux.md "Library") on the shared catalog.</summary>
public class LibraryBrowseTests
{
    private static readonly Catalog Catalog = Catalog.Load(Path.Combine(FixtureTests.FixturesDir, "library", "catalog.json"));

    private static string[] Ids(IEnumerable<Piece> pieces) => [.. pieces.Select(p => p.Id)];

    private static string[] Search(string query) => Ids(LibraryBrowse.Apply(Catalog, Catalog.Pieces, new LibraryFilter(Query: query)));

    [Fact]
    public void TheCatalogLoadsWithItsLevelsFacetsAndPieces()
    {
        Assert.Equal(43, Catalog.Pieces.Count);
        Assert.Equal(("启蒙", "Starter"), (Catalog.Levels[0].Name.Zh, Catalog.Levels[0].Name.En));
        Assert.Equal(["period", "type", "origin", "skill"], Catalog.Facets.Select(f => f.Id));
        var jasmine = Catalog.Pieces.Single(p => p.Id == "jasmine-flower");
        Assert.Equal(("茉莉花", "Jasmine Flower", 2, "library/scores/jasmine-flower.musicxml"), (jasmine.Title.Zh, jasmine.Title.En, jasmine.Level, jasmine.File));
    }

    [Theory]
    [InlineData("mlh", "jasmine-flower")]
    [InlineData("molihua", "jasmine-flower")]
    [InlineData("Mo Li Hua", "jasmine-flower")]
    [InlineData("茉莉", "jasmine-flower")]
    [InlineData("JASMINE  flower", "jasmine-flower")]
    [InlineData("fur elise", "fur-elise")]
    [InlineData("gymnopedie", "satie-gymnopedie-1")]
    [InlineData("吉诺佩蒂", "satie-gymnopedie-1")]
    public void SearchFindsTitlesInBothLanguagesAndPinyin(string query, string id) => Assert.Contains(id, Search(query));

    [Fact]
    public void PinyinMatchesOnlyWholeSyllablesOrInitials()
    {
        Assert.DoesNotContain("jasmine-flower", Search("olih")); // inside syllables
        Assert.DoesNotContain("jasmine-flower", Search("mlhx"));
        Assert.Contains("jasmine-flower", Search("lihua"));
        Assert.Equal(Search("xiao xing xing"), Search("xxx"));
    }

    [Fact]
    public void SearchFindsComposersInBothLanguages()
    {
        var chopin = Catalog.Pieces.Where(p => p.Composer.En.Contains("Chopin", StringComparison.Ordinal)).Select(p => p.Id).Order();
        Assert.Equal(chopin, Search("chopin").Order());
        Assert.Equal(chopin, Search(Catalog.Pieces.First(p => p.Composer.En.Contains("Chopin", StringComparison.Ordinal)).Composer.Zh).Order());
    }

    [Fact]
    public void TagsAreOrWithinAFacetAndAndAcrossFacetsAndLength()
    {
        var chinaOrJapan = LibraryBrowse.Apply(Catalog, Catalog.Pieces, new LibraryFilter(Tags: ["china", "japan"])).ToList();
        Assert.Equal(Catalog.Pieces.Count(p => p.Tags.Contains("china") || p.Tags.Contains("japan")), chinaOrJapan.Count);
        Assert.Contains(chinaOrJapan, p => p.Tags.Contains("japan"));

        var folkFromChina = LibraryBrowse.Apply(Catalog, Catalog.Pieces, new LibraryFilter(Tags: ["china", "folk"])).ToList();
        Assert.NotEmpty(folkFromChina);
        Assert.All(folkFromChina, p => Assert.True(p.Tags.Contains("china") && p.Tags.Contains("folk")));

        var shortLevel1 = LibraryBrowse.Apply(Catalog, Catalog.Pieces, new LibraryFilter(Level: 1, Lengths: [PieceLength.Short])).ToList();
        Assert.Equal(Catalog.Pieces.Count(p => p.Level == 1 && p.DurationSeconds < 60), shortLevel1.Count);
        Assert.Empty(LibraryBrowse.Apply(Catalog, Catalog.Pieces, new LibraryFilter(Level: 1, Lengths: [PieceLength.Long])));
    }

    [Theory]
    [InlineData(59, PieceLength.Short)]
    [InlineData(60, PieceLength.Medium)]
    [InlineData(180, PieceLength.Medium)]
    [InlineData(181, PieceLength.Long)]
    public void LengthIsDerivedFromTheDuration(int seconds, PieceLength length) =>
        Assert.Equal(length, (Catalog.Pieces[0] with { DurationSeconds = seconds }).Length);

    [Fact]
    public void AnImportedScoreUsesTheTitlesLevelAndTagsGivenOnImport()
    {
        var mine = Piece.Imported("imported:m.musicxml", "m", "m.musicxml", zh: "我的曲子", en: "", level: 2, tags: ["china"]);
        Assert.Equal(("我的曲子", "我的曲子", 2), (mine.Title.Zh, mine.Title.En, mine.Level));
        var all = Catalog.Pieces.Append(mine).ToList();
        Assert.Contains(mine, LibraryBrowse.Apply(Catalog, all, new LibraryFilter(Query: "我的", Level: 2, Tags: ["china"])));

        var bare = Piece.Imported("imported:b.musicxml", "b", "b.musicxml", level: 9);
        Assert.Equal(("b", "b", (int?)null), (bare.Title.Zh, bare.Title.En, bare.Level));
    }

    [Fact]
    public void SortsByLevelTitleOrRecentPractice()
    {
        var imported = Piece.Imported("imported:a.musicxml", "Aaa my piece", "a.musicxml");
        var all = Catalog.Pieces.Append(imported).ToList();
        var byLevel = LibraryBrowse.Sort(all, LibrarySort.Level, _ => null).ToList();
        Assert.Equal(byLevel.Select(p => p.Level ?? 99), byLevel.Select(p => p.Level ?? 99).Order());
        Assert.Same(imported, byLevel[^1]);

        Assert.Same(imported, LibraryBrowse.Sort(all, LibrarySort.Title, _ => null).First());

        var t = DateTimeOffset.Parse("2026-01-01T00:00:00Z", System.Globalization.CultureInfo.InvariantCulture);
        DateTimeOffset? Last(Piece p) => p.Id switch { "sakura" => t, "liszt-liebestraum-3" => t.AddDays(1), _ => null };
        var recent = LibraryBrowse.Sort(all, LibrarySort.Recent, Last).ToList();
        Assert.Equal(["liszt-liebestraum-3", "sakura"], recent.Take(2).Select(p => p.Id));
        Assert.Equal(byLevel.Where(p => Last(p) is null), recent.Skip(2));
    }

    [Fact]
    public void KidShelvesGoUpByLevelWithUnratedLastAndOpenAtTheHighestStarredLevel()
    {
        var imported = Piece.Imported("imported:a.musicxml", "a", "a.musicxml");
        var shelves = LibraryBrowse.Shelves(Catalog.Pieces.Append(imported));
        Assert.Equal([1, 2, 3, 4, 5, 6, null], shelves.Select(s => s.Level));
        Assert.Equal([imported], shelves[^1].Pieces);
        Assert.Equal(Catalog.Pieces.Count(p => p.Level == 3), shelves[2].Pieces.Count);

        Assert.Equal(1, LibraryBrowse.StartLevel(Catalog.Pieces, _ => 0));

        var hidden = LibraryBrowse.Shelves(Catalog.Pieces.Append(imported), [2, 6]);
        Assert.Equal([1, 3, 4, 5, null], hidden.Select(s => s.Level));
        Assert.Equal(4, LibraryBrowse.StartLevel(Catalog.Pieces, p => p.Id is "sakura" or "fur-elise" ? 1 : 0));
        Assert.Equal(1, LibraryBrowse.StartLevel([imported], _ => 3)); // an unrated piece does not move the shelf
    }

    [Fact]
    public void ACatalogWithATagOutsideItsVocabularyIsRefused()
    {
        var json = File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "library", "catalog.json")).Replace("\"five-finger\",", "\"no-such-tag\",", StringComparison.Ordinal);
        using var stream = new MemoryStream(System.Text.Encoding.UTF8.GetBytes(json));
        Assert.Throws<InvalidDataException>(() => Catalog.Load(stream));
    }
}
