using System.Globalization;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// Rewrites Verovio SVG into the subset Direct2D (Win2D CanvasSvgDocument) draws:
/// no CSS (<c>stroke:currentColor</c> becomes an inherited stroke attribute), no text, no nested &lt;svg&gt;.
/// Element ids are kept so notes can be highlighted by id.
/// </summary>
public static partial class SvgForDirect2D
{
    private static readonly XNamespace Svg = "http://www.w3.org/2000/svg";

    /// <summary>A drawn page. <paramref name="Measures"/> and <paramref name="MeasureOfNote"/> locate measures for following (R8.11).</summary>
    public sealed record Page(string Svg, double Width, double Height, IReadOnlyList<MeasureBox>? Measures = null, IReadOnlyDictionary<string, int>? MeasureOfNote = null);

    /// <summary>A drawn measure: its staff lines' box as fractions of the page (0..1), and its system's index on the page.</summary>
    public sealed record MeasureBox(string Id, int System, double Left, double Top, double Right, double Bottom);

    public static Page Normalize(string verovioSvg)
    {
        var doc = XDocument.Parse(verovioSvg);
        var root = doc.Root ?? throw new FormatException("Empty SVG.");
        var width = Px(root.Attribute("width"));
        var height = Px(root.Attribute("height"));
        // With svgViewBox=true Verovio writes only a viewBox on the root.
        if ((width <= 0 || height <= 0) && ((string?)root.Attribute("viewBox"))?.Split(' ', StringSplitOptions.RemoveEmptyEntries) is [_, _, var vw, var vh])
        {
            width = double.Parse(vw, CultureInfo.InvariantCulture);
            height = double.Parse(vh, CultureInfo.InvariantCulture);
        }

        foreach (var e in root.Descendants().Where(e => e.Name == Svg + "style" || e.Name == Svg + "desc" || e.Name == Svg + "title" || e.Name == Svg + "text").ToList())
        {
            e.Remove();
        }
        // Verovio hides placeholders (e.g. section milestones drawn as circles) with CSS, which Direct2D ignores.
        foreach (var e in root.Descendants(Svg + "g").Where(IsPlaceholder).ToList())
        {
            e.Remove();
        }

        var inner = root.Elements(Svg + "svg").FirstOrDefault();
        var viewBox = (string?)inner?.Attribute("viewBox") ?? $"0 0 {width.ToString(CultureInfo.InvariantCulture)} {height.ToString(CultureInfo.InvariantCulture)}";
        var (measures, measureOfNote) = Measures(inner ?? root, viewBox);
        var body = new XElement(Svg + "g",
            new XAttribute("fill", "black"),
            new XAttribute("stroke", "black"));
        if (inner is not null)
        {
            body.Add(inner.Nodes());
            inner.Remove();
        }

        var defs = root.Elements(Svg + "defs").ToList();
        foreach (var d in defs)
        {
            d.Remove();
        }

        // Relative size: the page scales to whatever viewport it is drawn into (Width/Height keep its aspect).
        var output = new XElement(Svg + "svg",
            new XAttribute("width", "100%"),
            new XAttribute("height", "100%"),
            new XAttribute("viewBox", viewBox),
            new XAttribute(XNamespace.Xmlns + "xlink", "http://www.w3.org/1999/xlink"),
            defs, body);
        // Glyph definitions are filled shapes; give them no stroke so the inherited one does not thicken them.
        foreach (var path in output.Elements(Svg + "defs").Descendants(Svg + "path"))
        {
            path.SetAttributeValue("stroke", "none");
        }

        return new Page(output.ToString(SaveOptions.DisableFormatting), width, height, measures, measureOfNote);
    }

    private static (List<MeasureBox>, Dictionary<string, int>) Measures(XElement scope, string viewBox)
    {
        var vb = viewBox.Split(' ', StringSplitOptions.RemoveEmptyEntries).Select(v => double.Parse(v, CultureInfo.InvariantCulture)).ToArray();
        var boxes = new List<MeasureBox>();
        var ofNote = new Dictionary<string, int>();
        if (vb.Length != 4 || vb[2] <= 0 || vb[3] <= 0)
        {
            return (boxes, ofNote);
        }

        var systems = scope.Descendants(Svg + "g").Where(g => HasClass(g, "system")).ToList();
        foreach (var measure in scope.Descendants(Svg + "g").Where(g => HasClass(g, "measure")))
        {
            var id = (string?)measure.Attribute("id");
            var system = measure.Ancestors(Svg + "g").FirstOrDefault(g => HasClass(g, "system"));
            var points = measure.Descendants(Svg + "g").Where(g => HasClass(g, "staff"))
                .SelectMany(staff => staff.Elements(Svg + "path"))
                .SelectMany(path => Points(path, Offset(path)))
                .ToList();
            if (id is null || system is null || points.Count == 0)
            {
                continue;
            }

            foreach (var note in measure.Descendants(Svg + "g").Where(g => HasClass(g, "note")))
            {
                if ((string?)note.Attribute("id") is { } noteId)
                {
                    ofNote[noteId] = boxes.Count;
                }
            }

            boxes.Add(new MeasureBox(
                id,
                systems.IndexOf(system),
                (points.Min(p => p.X) - vb[0]) / vb[2],
                (points.Min(p => p.Y) - vb[1]) / vb[3],
                (points.Max(p => p.X) - vb[0]) / vb[2],
                (points.Max(p => p.Y) - vb[1]) / vb[3]));
        }

        return (boxes, ofNote);
    }

    private static bool HasClass(XElement e, string name) =>
        ((string?)e.Attribute("class"))?.Split(' ', StringSplitOptions.RemoveEmptyEntries).Contains(name) == true;

    // Sum of the translate() transforms on the element and its ancestors (Verovio uses only translations here).
    private static (double X, double Y) Offset(XElement e)
    {
        double x = 0, y = 0;
        foreach (var a in e.AncestorsAndSelf())
        {
            if ((string?)a.Attribute("transform") is { } t && TranslateRx().Match(t) is { Success: true } m)
            {
                x += double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture);
                y += m.Groups[2].Success ? double.Parse(m.Groups[2].Value, CultureInfo.InvariantCulture) : 0;
            }
        }

        return (x, y);
    }

    private static IEnumerable<(double X, double Y)> Points(XElement path, (double X, double Y) offset)
    {
        var numbers = NumberRx().Matches((string?)path.Attribute("d") ?? "").Select(m => double.Parse(m.Value, CultureInfo.InvariantCulture)).ToList();
        for (var i = 0; i + 1 < numbers.Count; i += 2)
        {
            yield return (numbers[i] + offset.X, numbers[i + 1] + offset.Y);
        }
    }

    [System.Text.RegularExpressions.GeneratedRegex(@"translate\(\s*(-?[\d.]+)(?:[\s,]+(-?[\d.]+))?\s*\)")]
    private static partial System.Text.RegularExpressions.Regex TranslateRx();

    [System.Text.RegularExpressions.GeneratedRegex(@"-?\d+(?:\.\d+)?")]
    private static partial System.Text.RegularExpressions.Regex NumberRx();

    private static bool IsPlaceholder(XElement e) =>
        ((string?)e.Attribute("class"))?.Split(' ', StringSplitOptions.RemoveEmptyEntries).Contains("placeholder") == true;

    private static double Px(XAttribute? a) =>
        a is null ? 0 : double.Parse(((string)a).Replace("px", ""), CultureInfo.InvariantCulture);
}
