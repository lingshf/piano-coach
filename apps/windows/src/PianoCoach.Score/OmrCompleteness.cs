using System.Text.RegularExpressions;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// Whether a recognised score plausibly covers the page it was read from. Audiveris can read a poor image (a small
/// screenshot whose staff lines have partly vanished) into a score of one measure and still succeed; that must not be
/// added as the piece. The staves are counted in the image independently of Audiveris, and its own count of systems
/// from its log is used as well; the recognised score must have at least two measures per system (the last system may
/// hold one, so a one-measure piece on one system is complete), a time signature, and notes on most of its staves.
/// Limitation: a real multi-system page with one measure on most systems is taken as incomplete.
/// </summary>
public static partial class OmrCompleteness
{
    /// <summary>A recognised score with fewer measures than this per system (one fewer on the last) is incomplete.</summary>
    public const int MinMeasuresPerSystem = 2;

    /// <summary>
    /// The number of five-line staves in a grayscale page (one byte per pixel, row by row, 0 black): rows where most of
    /// the page (without a dark frame such as a phone's border) is ink are staff lines; lines one interline apart form a
    /// staff. A staff of a small screenshot may have lost a line or two to the scaling, so three lines spanning four
    /// interlines count. A skewed photo has no such rows: it counts 0, and only Audiveris's count is used.
    /// </summary>
    public static int CountStaves(ReadOnlySpan<byte> gray, int width, int height)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(width);
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(height);
        if (gray.Length < (long)width * height)
        {
            throw new ArgumentException("The pixel buffer is smaller than width × height.", nameof(gray));
        }

        gray = gray[..(width * height)];
        var dark = Percentile(gray, 0.75) - 40;
        if (dark <= 0)
        {
            return 0;
        }

        // Columns that are ink from top to bottom are a frame, not music.
        var inkInColumn = new int[width];
        for (var y = 0; y < height; y++)
        {
            var row = gray.Slice(y * width, width);
            for (var x = 0; x < width; x++)
            {
                if (row[x] < dark)
                {
                    inkInColumn[x]++;
                }
            }
        }

        var page = new bool[width];
        var pageWidth = 0;
        for (var x = 0; x < width; x++)
        {
            page[x] = inkInColumn[x] <= height * 0.6;
            pageWidth += page[x] ? 1 : 0;
        }

        if (pageWidth == 0)
        {
            return 0;
        }

        var lines = new List<double>();
        var start = -1;
        for (var y = 0; y <= height; y++)
        {
            var isLine = y < height && InkShare(gray.Slice(y * width, width), page, pageWidth, dark) >= 0.35;
            if (isLine && start < 0)
            {
                start = y;
            }
            else if (!isLine && start >= 0)
            {
                lines.Add((start + y - 1) / 2.0);
                start = -1;
            }
        }

        return Staves(lines);
    }

    /// <summary>The systems Audiveris found, from the "Systems: #1[1, 2] #2[3, 4]" line it logs for every page.</summary>
    public static int AudiverisSystems(string log) =>
        SystemsLine().Matches(log).Sum(m => SystemEntry().Count(m.Groups[1].Value));

    /// <summary>
    /// Why the recognised scores (MusicXML) do not cover the page, or null when they plausibly do. The page has
    /// <paramref name="imageStaves"/> staves (0 when not counted) and Audiveris found <paramref name="audiverisSystems"/> systems.
    /// </summary>
    public static string? Incomplete(int imageStaves, int audiverisSystems, IEnumerable<string> musicXml)
    {
        // Staves per system: those of the score with the most. All staves and the empty ones are counted over every
        // score, so the share of empty staves compares like with like.
        int measures = 0, perSystem = 0, staves = 0, empty = 0;
        var time = false;
        foreach (var xml in musicXml)
        {
            var root = XDocument.Parse(xml).Root;
            if (root is null)
            {
                continue;
            }

            var parts = root.Elements("part").ToList();
            measures += parts.FirstOrDefault()?.Elements("measure").Count() ?? 0;
            time |= root.Descendants("time").Any();
            var perScore = 0;
            foreach (var part in parts)
            {
                var count = Math.Max(1, part.Descendants("staves").Select(s => int.TryParse(s.Value, out var n) ? n : 1).DefaultIfEmpty(1).Max());
                var played = part.Descendants("note")
                    .Where(n => n.Element("rest") is null)
                    .Select(n => int.TryParse(n.Element("staff")?.Value, out var s) ? s : 1)
                    .ToHashSet();
                empty += Enumerable.Range(1, count).Count(s => !played.Contains(s));
                perScore += count;
            }

            perSystem = Math.Max(perSystem, perScore);
            staves += perScore;
        }

        if (perSystem == 0 || measures == 0)
        {
            return "Audiveris recognised no measures.";
        }

        var systems = Math.Max(audiverisSystems, imageStaves / perSystem);
        if (measures < (MinMeasuresPerSystem * systems) - 1)
        {
            var seen = systems > audiverisSystems ? $"The page has {imageStaves} staves" : $"Audiveris found {systems} systems on the page";
            return $"{seen}, but only {measures} measure(s) were recognised.";
        }

        if (!time)
        {
            return "No time signature was recognised.";
        }

        if (empty * 2 > staves)
        {
            return $"{empty} of {staves} staves have no notes.";
        }

        return null;
    }

    private static double InkShare(ReadOnlySpan<byte> row, bool[] page, int pageWidth, int dark)
    {
        var ink = 0;
        for (var x = 0; x < row.Length; x++)
        {
            if (page[x] && row[x] < dark)
            {
                ink++;
            }
        }

        return ink / (double)pageWidth;
    }

    private static int Staves(List<double> lines)
    {
        if (lines.Count < 3)
        {
            return 0;
        }

        var gaps = lines.Zip(lines.Skip(1), (a, b) => b - a).Order().ToList();
        var interline = gaps[gaps.Count / 4];
        if (interline < 2.5)
        {
            return 0;
        }

        var count = 0;
        var first = 0;
        for (var i = 1; i <= lines.Count; i++)
        {
            if (i < lines.Count && lines[i] - lines[i - 1] <= 2.2 * interline)
            {
                continue;
            }

            var span = lines[i - 1] - lines[first];
            if (i - first >= 3 && span >= 2.8 * interline && span <= 4.6 * interline)
            {
                count++;
            }

            first = i;
        }

        return count;
    }

    private static int Percentile(ReadOnlySpan<byte> gray, double share)
    {
        Span<long> histogram = stackalloc long[256];
        foreach (var value in gray)
        {
            histogram[value]++;
        }

        long seen = 0;
        for (var v = 0; v < 256; v++)
        {
            seen += histogram[v];
            if (seen >= gray.Length * share)
            {
                return v;
            }
        }

        return 255;
    }

    [GeneratedRegex(@"Systems: ((?:#\d+\[[\d,\s]+\]\s*)+)")]
    private static partial Regex SystemsLine();

    [GeneratedRegex(@"#\d+\[")]
    private static partial Regex SystemEntry();
}
