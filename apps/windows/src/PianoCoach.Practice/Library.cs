using System.Globalization;
using System.Text;
using System.Text.Json;

namespace PianoCoach.Practice;

/// <summary>A text in Chinese and English.</summary>
public sealed record Bilingual(string Zh, string En);

/// <summary>A title or composer: Chinese, English and the toneless pinyin of the Chinese (syllables separated by spaces).</summary>
public sealed record Named(string Zh, string En, string Pinyin);

/// <summary>One of the six fixed levels (D12); the exam grades are a guide only.</summary>
public sealed record LibraryLevel(int Level, Bilingual Name, string Abrsm, string CmaGrade, Bilingual Description);

/// <summary>A tag facet (period, type, origin, skill) with its tags in catalog order.</summary>
public sealed record TagFacet(string Id, Bilingual Label, IReadOnlyList<KeyValuePair<string, Bilingual>> Values);

#pragma warning disable CA1720 // short, medium and long are the D12 length names, not types
public enum PieceLength
{
    Short,
    Medium,
    Long,
}
#pragma warning restore CA1720

public enum LibrarySort
{
    Level,
    Title,
    Recent,
}

/// <summary>
/// One library piece (D12). <see cref="Level"/> is null only for an imported score (the "未分级 Unrated" shelf).
/// </summary>
public sealed record Piece(string Id, Named Title, Named Composer, int? Level, IReadOnlyList<string> Tags, string Key, string Metre,
    double Tempo, int Measures, int DurationSeconds, string Source, string File, string Licence, string LicenceUrl, string Attribution)
{
    /// <summary>Short under 1 minute, medium 1–3 minutes, long over 3 minutes; derived, never stored (D12).</summary>
    public PieceLength Length => DurationSeconds < 60 ? PieceLength.Short : DurationSeconds <= 180 ? PieceLength.Medium : PieceLength.Long;

    /// <summary>
    /// A user's own score: the titles, level and tags given on import (a missing title takes the other, or the file name;
    /// no level puts it on the "未分级 Unrated" shelf), and the composer, key, metre, tempo, measures and length read from
    /// the file (<paramref name="details"/>), so it browses, filters and searches like a built-in piece.
    /// </summary>
    public static Piece Imported(string id, string name, string file, string zh = "", string en = "", int? level = null,
        IReadOnlyList<string>? tags = null, ImportedDetails? details = null)
    {
        var d = details ?? ImportedDetails.None;
        return new(id, new Named(zh.Length > 0 ? zh : en.Length > 0 ? en : name, en.Length > 0 ? en : zh.Length > 0 ? zh : name, ""),
            new Named(d.ComposerZh.Length > 0 ? d.ComposerZh : d.ComposerEn, d.ComposerEn.Length > 0 ? d.ComposerEn : d.ComposerZh, ""),
            level is >= 1 and <= 6 ? level : null, tags ?? [], d.Key, d.Metre, d.Tempo, d.Measures, Math.Max(0, d.DurationSeconds),
            "imported", file, "", "", "");
    }
}

/// <summary>What an imported score's file says about it: the composer (as given on import) and the played facts.</summary>
public sealed record ImportedDetails(string ComposerZh, string ComposerEn, string Key, string Metre, double Tempo, int Measures, int DurationSeconds)
{
    public static ImportedDetails None { get; } = new("", "", "", "", 0, 0, 0);
}

/// <summary>The shared library catalog, <c>fixtures/library/catalog.json</c> (D12).</summary>
public sealed class Catalog
{
    private Catalog(IReadOnlyList<LibraryLevel> levels, IReadOnlyList<TagFacet> facets, IReadOnlyList<Piece> pieces)
    {
        Levels = levels;
        Facets = facets;
        Pieces = pieces;
        FacetOf = facets.SelectMany(f => f.Values.Select(v => (Tag: v.Key, f.Id))).ToDictionary(x => x.Tag, x => x.Id);
    }

    public IReadOnlyList<LibraryLevel> Levels { get; }

    public IReadOnlyList<TagFacet> Facets { get; }

    public IReadOnlyList<Piece> Pieces { get; }

    /// <summary>The facet of each tag in the vocabulary.</summary>
    public IReadOnlyDictionary<string, string> FacetOf { get; }

    public LibraryLevel? Level(int? level) => Levels.FirstOrDefault(l => l.Level == level);

    public static Catalog Load(string path)
    {
        using var stream = System.IO.File.OpenRead(path);
        return Load(stream);
    }

    /// <summary>Reads a catalog; throws <see cref="InvalidDataException"/> if it is not a schema-1 catalog this app can use.</summary>
    public static Catalog Load(Stream stream)
    {
        try
        {
            using var doc = JsonDocument.Parse(stream);
            var root = doc.RootElement;
            if (root.GetProperty("schemaVersion").GetInt32() != 1)
            {
                throw new InvalidDataException("Unknown catalog schema version.");
            }

            var levels = root.GetProperty("levels").EnumerateArray().Select(l => new LibraryLevel(
                l.GetProperty("level").GetInt32(), Text(l.GetProperty("name")), l.GetProperty("abrsm").GetString()!,
                l.GetProperty("cmaGrade").GetString()!, Text(l.GetProperty("description")))).ToList();
            if (!levels.Select(l => l.Level).SequenceEqual(Enumerable.Range(1, 6)))
            {
                throw new InvalidDataException("The catalog must list levels 1 to 6 in order.");
            }

            var facets = root.GetProperty("tags").EnumerateObject().Select(f => new TagFacet(f.Name, Text(f.Value.GetProperty("label")),
                f.Value.GetProperty("values").EnumerateObject().Select(v => KeyValuePair.Create(v.Name, Text(v.Value))).ToList())).ToList();
            var vocabulary = facets.SelectMany(f => f.Values.Select(v => v.Key)).ToHashSet();
            var pieces = new List<Piece>();
            foreach (var p in root.GetProperty("pieces").EnumerateArray())
            {
                var level = p.GetProperty("level");
                var licence = p.GetProperty("licence");
                var piece = new Piece(p.GetProperty("id").GetString()!, Name(p.GetProperty("title")), Name(p.GetProperty("composer")),
                    level.ValueKind == JsonValueKind.Null ? null : level.GetInt32(),
                    p.GetProperty("tags").EnumerateArray().Select(t => t.GetString()!).ToList(), p.GetProperty("key").GetString()!,
                    p.GetProperty("metre").GetString()!, p.GetProperty("tempo").GetDouble(), p.GetProperty("measures").GetInt32(),
                    p.GetProperty("durationSeconds").GetInt32(), p.GetProperty("source").GetString()!, p.GetProperty("file").GetString()!,
                    licence.GetProperty("name").GetString()!, licence.GetProperty("url").GetString()!, p.GetProperty("attribution").GetString()!);
                if (piece.Level is < 1 or > 6 || (piece.Level is null && piece.Source != "imported") || piece.Tags.Any(t => !vocabulary.Contains(t)))
                {
                    throw new InvalidDataException($"Piece {piece.Id} has a level or tag outside the catalog's scale and vocabulary.");
                }

                pieces.Add(piece);
            }

            if (pieces.Select(p => p.Id).Distinct().Count() != pieces.Count)
            {
                throw new InvalidDataException("The catalog lists a piece id twice.");
            }

            return new Catalog(levels, facets, pieces);
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException or FormatException)
        {
            throw new InvalidDataException("The library catalog could not be read: " + e.Message, e);
        }

        static Bilingual Text(JsonElement e) => new(e.GetProperty("zh").GetString()!, e.GetProperty("en").GetString()!);

        static Named Name(JsonElement e) => new(e.GetProperty("zh").GetString()!, e.GetProperty("en").GetString()!, e.GetProperty("pinyin").GetString()!);
    }
}

/// <summary>What the library browser shows: a level (0 = unrated, null = all), tags, lengths and a search.</summary>
public sealed record LibraryFilter(int? Level = null, IReadOnlyCollection<string>? Tags = null, IReadOnlyCollection<PieceLength>? Lengths = null,
    string Query = "");

/// <summary>Search, filters, sort and kid shelves of the library (docs/ux.md "Library").</summary>
public static class LibraryBrowse
{
    /// <summary>
    /// True if <paramref name="query"/> is found in the Chinese or English title or composer, ignoring case, spaces,
    /// punctuation and accents, or matches whole pinyin syllables or their initials ("mlh" finds 茉莉花).
    /// </summary>
    public static bool Matches(Piece piece, string query)
    {
        var q = Fold(query);
        if (q.Length == 0)
        {
            return true;
        }

        return new[] { piece.Title.Zh, piece.Title.En, piece.Composer.Zh, piece.Composer.En }.Any(t => Fold(t).Contains(q, StringComparison.Ordinal))
            || Pinyin(piece.Title.Pinyin, q) || Pinyin(piece.Composer.Pinyin, q);
    }

    /// <summary>
    /// Filters within a facet are OR, across facets (and length) AND; the search must match too.
    /// </summary>
    public static IEnumerable<Piece> Apply(Catalog catalog, IEnumerable<Piece> pieces, LibraryFilter filter)
    {
        ArgumentNullException.ThrowIfNull(catalog);
        var byFacet = (filter.Tags ?? []).GroupBy(t => catalog.FacetOf.GetValueOrDefault(t, "")).ToList();
        return pieces.Where(p =>
            (filter.Level is not { } level || (p.Level ?? 0) == level)
            && byFacet.All(f => f.Any(p.Tags.Contains))
            && (filter.Lengths is not { Count: > 0 } lengths || lengths.Contains(p.Length))
            && Matches(p, filter.Query));
    }

    /// <summary>
    /// By level (unrated last, then title), by title, or most recently practised first (never-practised last, by level).
    /// Titles sort in the app's language: English when <paramref name="chinese"/> is false.
    /// </summary>
    public static IEnumerable<Piece> Sort(IEnumerable<Piece> pieces, LibrarySort sort, Func<Piece, DateTimeOffset?> lastPractised, bool chinese = false)
    {
        var culture = chinese ? CultureInfo.GetCultureInfo("zh-CN") : CultureInfo.InvariantCulture;
        var titles = StringComparer.Create(culture, CompareOptions.IgnoreCase);
        string Title(Piece p) => chinese ? p.Title.Zh : p.Title.En;
        var byLevel = pieces.OrderBy(p => p.Level ?? int.MaxValue).ThenBy(Title, titles);
        return sort switch
        {
            LibrarySort.Title => pieces.OrderBy(Title, titles).ThenBy(p => p.Level ?? int.MaxValue),
            LibrarySort.Recent => byLevel.OrderByDescending(p => lastPractised(p) ?? DateTimeOffset.MinValue),
            _ => byLevel,
        };
    }

    /// <summary>
    /// The kid shelves: one per level from 启蒙 upwards that has pieces, then 未分级 Unrated (level null) if any; levels in
    /// <paramref name="hidden"/> (hidden by the parent) are left out.
    /// </summary>
    public static IReadOnlyList<(int? Level, IReadOnlyList<Piece> Pieces)> Shelves(IEnumerable<Piece> pieces, IReadOnlyCollection<int>? hidden = null) =>
        pieces.Where(p => p.Level is not { } l || hidden?.Contains(l) != true).GroupBy(p => p.Level).OrderBy(g => g.Key ?? int.MaxValue)
            .Select(g => (g.Key, (IReadOnlyList<Piece>)Sort(g, LibrarySort.Level, _ => null, chinese: true).ToList())).ToList();

    /// <summary>The shelf the kid home opens at: the highest level with a starred piece, else 启蒙 (level 1).</summary>
    public static int StartLevel(IEnumerable<Piece> pieces, Func<Piece, int> bestStars) =>
        pieces.Where(p => p.Level is not null && bestStars(p) > 0).Select(p => p.Level!.Value).DefaultIfEmpty(1).Max();

    /// <summary>Lower case with accents, spaces and punctuation removed.</summary>
    public static string Fold(string text)
    {
        var sb = new StringBuilder(text.Length);
        foreach (var c in text.Normalize(NormalizationForm.FormD))
        {
            if (char.IsLetterOrDigit(c) && CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
            {
                sb.Append(char.ToLowerInvariant(c));
            }
        }

        return sb.ToString();
    }

    /// <summary>A run of whole syllables ("molihua", "li hua") or of their initials ("mlh").</summary>
    private static bool Pinyin(string pinyin, string q)
    {
        var syllables = pinyin.Split(' ', StringSplitOptions.RemoveEmptyEntries);
        for (var start = 0; start < syllables.Length; start++)
        {
            var joined = "";
            var initials = "";
            for (var end = start; end < syllables.Length; end++)
            {
                joined += syllables[end];
                initials += syllables[end][0];
                if (joined == q || initials == q)
                {
                    return true;
                }
            }
        }

        return false;
    }
}
