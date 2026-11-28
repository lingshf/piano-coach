using System.Globalization;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// Rewrites Verovio SVG into the subset Direct2D (Win2D CanvasSvgDocument) draws:
/// no CSS (<c>stroke:currentColor</c> becomes an inherited stroke attribute), no text, no nested &lt;svg&gt;.
/// Element ids are kept so notes can be highlighted by id.
/// </summary>
public static class SvgForDirect2D
{
    private static readonly XNamespace Svg = "http://www.w3.org/2000/svg";

    public sealed record Page(string Svg, double Width, double Height);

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

        return new Page(output.ToString(SaveOptions.DisableFormatting), width, height);
    }

    private static bool IsPlaceholder(XElement e) =>
        ((string?)e.Attribute("class"))?.Split(' ', StringSplitOptions.RemoveEmptyEntries).Contains("placeholder") == true;

    private static double Px(XAttribute? a) =>
        a is null ? 0 : double.Parse(((string)a).Replace("px", ""), CultureInfo.InvariantCulture);
}
