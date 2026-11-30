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

    /// <summary>M0 #69 R1: 16 whole notes in 4/4 at 60 BPM play 64 s, so the import is medium, not short; its composer is searchable.</summary>
    [Fact]
    public void AnImportedScoreTakesItsLengthAndComposerFromTheFile()
    {
        var notes = string.Concat(Enumerable.Range(1, 16).Select(m =>
            $"<measure number=\"{m}\">{(m == 1 ? "<attributes><divisions>1</divisions><key><fifths>-1</fifths><mode>minor</mode></key><time><beats>4</beats><beat-type>4</beat-type></time></attributes><sound tempo=\"60\"/>" : "")}" +
            "<note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><type>whole</type></note></measure>"));
        var xml = "<score-partwise version=\"4.0\"><work><work-title>Slow Song</work-title></work>" +
            "<identification><creator type=\"lyricist\">Nobody</creator><creator type=\"composer\">Anna Example</creator></identification>" +
            "<part-list><score-part id=\"P1\"><part-name>Piano</part-name></score-part></part-list><part id=\"P1\">" + notes + "</part></score-partwise>";

        var facts = PianoCoach.Score.ScoreFacts.Read(xml);
        Assert.Equal(("Slow Song", "Anna Example", "D minor", "4/4", 60.0, 16, 64),
            (facts.Title, facts.Composer, facts.Key, facts.Metre, facts.Tempo, facts.Measures, facts.DurationSeconds));

        var piece = Piece.Imported("imported:slow.musicxml", "slow", "slow.musicxml", en: "Slow Song",
            details: new ImportedDetails("", facts.Composer, facts.Key, facts.Metre, facts.Tempo, facts.Measures, facts.DurationSeconds));
        Assert.Equal(PieceLength.Medium, piece.Length);
        var all = Catalog.Pieces.Append(piece).ToList();
        Assert.Contains(piece, LibraryBrowse.Apply(Catalog, all, new LibraryFilter(Lengths: [PieceLength.Medium])));
        Assert.DoesNotContain(piece, LibraryBrowse.Apply(Catalog, all, new LibraryFilter(Lengths: [PieceLength.Short])));
        Assert.Contains(piece, LibraryBrowse.Apply(Catalog, all, new LibraryFilter(Query: "anna example")));
        Assert.Equal(("Anna Example", "Anna Example"), (piece.Composer.Zh, piece.Composer.En));
    }

    /// <summary>The facts read on import agree with the catalog for every library piece, as validate_library.py checks.</summary>
    [Fact]
    public void ScoreFactsMatchTheCatalogForEveryLibraryPiece()
    {
        foreach (var p in Catalog.Pieces)
        {
            var f = PianoCoach.Score.ScoreFacts.Read(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, p.File)));
            Assert.True((f.Tempo, f.Measures, f.Metre) == (p.Tempo, p.Measures, p.Metre), $"{p.Id}: {f} vs {p.Tempo} {p.Measures} {p.Metre}");
            Assert.True(Fifths(f.Key) == Fifths(p.Key), $"{p.Id}: key {f.Key} vs {p.Key}");
            Assert.True(Math.Abs(f.DurationSeconds - p.DurationSeconds) <= Math.Max(5, 0.1 * f.DurationSeconds), $"{p.Id}: {f.DurationSeconds} s vs {p.DurationSeconds} s");
        }
    }

    /// <summary>Circle-of-fifths position of "F# minor" (relative keys share one), as in validate_library.py.</summary>
    private static int Fifths(string key)
    {
        var (tonic, mode) = (key.Split(' ')[0], key.Split(' ')[1]);
        var pc = ("C D EF G A B".IndexOf(tonic[0], StringComparison.Ordinal) + (tonic.EndsWith('#') ? 1 : tonic.EndsWith('b') ? -1 : 0) + 12) % 12;
        if (mode == "minor")
        {
            pc = (pc + 3) % 12;
        }

        var f = pc * 7 % 12;
        return f > 6 ? f - 12 : f;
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
