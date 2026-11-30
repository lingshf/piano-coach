namespace PianoCoach.Practice;

/// <summary>
/// Pieces from the private <c>lingshf/scores</c> repo (docs/ux.md Library): read in place from a local checkout when one is
/// available, never copied into the app or its builds. The checkout's <c>catalog.json</c> uses the library format (D12) with the
/// same levels and tags as the built-in catalog; each piece's <c>file</c> is relative to the checkout.
/// </summary>
public static class PrivateLibrary
{
    public const string Variable = "PIANOCOACH_PRIVATE_SCORES";
    public const string CatalogFile = "catalog.json";

    /// <summary>
    /// The checkout to read: <paramref name="configured"/> (from <see cref="Variable"/>) if set, else the first folder named
    /// <c>scores</c> with a catalog beside <paramref name="start"/> or one of its parents (for an app run from a piano-coach
    /// checkout, the scores checkout next to it). Null when there is none.
    /// </summary>
    public static string? Find(string? configured, string? start)
    {
        if (!string.IsNullOrWhiteSpace(configured))
        {
            return Path.GetFullPath(configured);
        }

        for (var dir = start is null ? null : new DirectoryInfo(Path.GetFullPath(start)); dir?.Parent is { } parent; dir = parent)
        {
            var candidate = Path.Combine(parent.FullName, "scores");
            if (!string.Equals(candidate, dir.FullName, StringComparison.OrdinalIgnoreCase) && File.Exists(Path.Combine(candidate, CatalogFile)))
            {
                return candidate;
            }
        }

        return null;
    }

    /// <summary>
    /// The private pieces under <paramref name="root"/> whose file exists, with <see cref="Piece.File"/> as a full path.
    /// Throws <see cref="InvalidDataException"/> when the catalog cannot be read, its levels or tags differ from
    /// <paramref name="shared"/>, a piece is not <c>"private"</c>, reuses a built-in id or points outside the checkout.
    /// </summary>
    public static IReadOnlyList<Piece> Load(string root, Catalog shared)
    {
        ArgumentNullException.ThrowIfNull(shared);
        var full = Path.GetFullPath(root);
        var catalog = Catalog.Load(Path.Combine(full, CatalogFile));
        if (!catalog.Levels.Select(l => (l.Level, l.Name)).SequenceEqual(shared.Levels.Select(l => (l.Level, l.Name)))
            || !Vocabulary(catalog).SetEquals(Vocabulary(shared)))
        {
            throw new InvalidDataException("The private catalog's levels and tags must match the app's library.");
        }

        var builtIn = shared.Pieces.Select(p => p.Id).ToHashSet();
        var inside = Path.TrimEndingDirectorySeparator(full) + Path.DirectorySeparatorChar;
        var pieces = new List<Piece>();
        foreach (var piece in catalog.Pieces)
        {
            var file = Path.GetFullPath(Path.Combine(full, piece.File));
            if (piece.Source != "private" || builtIn.Contains(piece.Id) || !file.StartsWith(inside, StringComparison.OrdinalIgnoreCase))
            {
                throw new InvalidDataException($"Private piece {piece.Id} must be \"private\", have its own id and a file inside the checkout.");
            }

            if (File.Exists(file))
            {
                pieces.Add(piece with { File = file });
            }
        }

        return pieces;
    }

    private static HashSet<string> Vocabulary(Catalog catalog) =>
        [.. catalog.Facets.SelectMany(f => f.Values.Select(v => f.Id + "/" + v.Key))];
}
