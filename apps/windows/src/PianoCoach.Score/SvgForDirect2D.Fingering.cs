using System.Collections.Concurrent;
using System.Globalization;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// The digits 1–5 for finger numbers: the SMuFL tuplet digits (U+E881–E885) of Verovio's Leipzig font, read from its
/// data/ folder. Direct2D draws no SVG text, so each Verovio fingering is redrawn with these glyphs.
/// </summary>
public sealed class FingerGlyphs
{
    private static readonly ConcurrentDictionary<string, FingerGlyphs?> Cache = new(StringComparer.OrdinalIgnoreCase);

    private FingerGlyphs(IReadOnlyDictionary<char, (string Path, double Width)> digits, double height, IReadOnlyDictionary<string, string> colors)
    {
        Digits = digits;
        Height = height;
        Colors = colors;
    }

    // A text digit is about this part of its font size tall (Verovio sets fingering in a text font).
    internal const double DigitHeight = 0.7;

    /// <summary>The digits' height in font units: scaled so it matches a text digit of Verovio's font size.</summary>
    internal double Height { get; }

    /// <summary>Each digit's path (font units, 1000 per em, y up) and advance width.</summary>
    internal IReadOnlyDictionary<char, (string Path, double Width)> Digits { get; }

    /// <summary>The fill of the finger on a note id (a suggestion's lighter colour); the others stay black.</summary>
    internal IReadOnlyDictionary<string, string> Colors { get; }

    /// <summary>The glyphs from <paramref name="resourcePath"/> (Verovio's data/), or null when they are missing.</summary>
    public static FingerGlyphs? Load(string resourcePath)
    {
        ArgumentNullException.ThrowIfNull(resourcePath);
        return Cache.GetOrAdd(resourcePath, static path =>
        {
            try
            {
                var boxes = XDocument.Load(Path.Combine(path, "Leipzig.xml")).Root!.Elements("g")
                    .ToDictionary(g => (string)g.Attribute("c")!, g => (W: double.Parse((string?)g.Attribute("h-a-x") ?? (string)g.Attribute("w")!, CultureInfo.InvariantCulture),
                        H: double.Parse((string)g.Attribute("h")!, CultureInfo.InvariantCulture)), StringComparer.Ordinal);
                var height = 0.0;
                var digits = new Dictionary<char, (string, double)>();
                for (var d = 1; d <= 5; d++)
                {
                    var code = $"E88{d}";
                    var glyph = XDocument.Load(Path.Combine(path, "Leipzig", code + ".xml")).Root!;
                    var d0 = (string?)glyph.Descendants().FirstOrDefault(e => e.Name.LocalName == "path")?.Attribute("d");
                    if (d0 is null || !boxes.TryGetValue(code, out var box))
                    {
                        return null;
                    }

                    digits[(char)('0' + d)] = (d0, box.W);
                    height = Math.Max(height, box.H);
                }

                return height > 0 ? new FingerGlyphs(digits, height, new Dictionary<string, string>()) : null;
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Xml.XmlException or FormatException or NullReferenceException)
            {
                return null;
            }
        });
    }

    /// <summary>These glyphs, drawing the fingers on the given note ids in the given colours.</summary>
    public FingerGlyphs WithColors(IReadOnlyDictionary<string, string> colors) => new(Digits, Height, colors);
}

public static partial class SvgForDirect2D
{
    private static readonly XNamespace XLink = "http://www.w3.org/1999/xlink";

    // Replaces each Verovio fingering's text (at its x, baseline y, centred, font-size in px) with digit glyphs and
    // returns their definitions, or null when there is no fingering.
    private static XElement? DrawFingers(XElement root, FingerGlyphs glyphs)
    {
        var used = new HashSet<char>();
        foreach (var fing in root.Descendants(Svg + "g").Where(g => HasClass(g, "fing")).ToList())
        {
            if (fing.Descendants(Svg + "text").FirstOrDefault() is not { } text)
            {
                continue;
            }

            var size = text.DescendantsAndSelf()
                .Select(e => Px(e.Attribute("font-size")))
                .LastOrDefault(s => s > 0);
            var digits = text.Value.Where(glyphs.Digits.ContainsKey).ToList();
            if (size <= 0 || digits.Count == 0)
            {
                continue;
            }

            var scale = size * FingerGlyphs.DigitHeight / glyphs.Height;
            var total = digits.Sum(c => glyphs.Digits[c].Width) * scale;
            var x = Px(text.Attribute("x"));
            var y = Px(text.Attribute("y"));
            x -= (string?)text.Attribute("text-anchor") switch
            {
                "middle" => total / 2,
                "end" => total,
                _ => 0,
            };
            var drawn = new XElement(Svg + "g");
            foreach (var c in digits)
            {
                used.Add(c);
                drawn.Add(new XElement(Svg + "use",
                    new XAttribute(XLink + "href", $"#pc-finger-{c}"),
                    new XAttribute("transform", FormattableString.Invariant($"translate({x:0.##}, {y:0.##}) scale({scale:0.####}, {scale:0.####})"))));
                x += glyphs.Digits[c].Width * scale;
            }

            if (((string?)fing.Attribute("data-startid"))?.TrimStart('#') is { } note && glyphs.Colors.TryGetValue(note, out var color))
            {
                drawn.SetAttributeValue("fill", color);
            }

            text.ReplaceWith(drawn);
        }

        return used.Count == 0
            ? null
            : new XElement(Svg + "defs", used.Order().Select(c => new XElement(Svg + "g",
                new XAttribute("id", $"pc-finger-{c}"),
                new XElement(Svg + "path", new XAttribute("transform", "scale(1,-1)"), new XAttribute("d", glyphs.Digits[c].Path)))));
    }
}
