using System.Numerics;
using Microsoft.Graphics.Canvas;
using Microsoft.Graphics.Canvas.Svg;
using Microsoft.Graphics.Canvas.UI.Xaml;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using PianoCoach.Score;
using Windows.Foundation;
using Windows.UI;

namespace PianoCoach.App;

/// <summary>Draws Verovio pages (normalized SVG) stacked vertically and colors notes by id.</summary>
public sealed partial class ScoreView : UserControl
{
    private readonly ScrollViewer _scroller = new() { HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
    private readonly CanvasControl _canvas = new() { ClearColor = Colors.White };
    private readonly Dictionary<string, Color> _colors = [];
    private IReadOnlyList<SvgForDirect2D.Page> _pages = [];
    private List<CanvasSvgDocument>? _documents;

    public ScoreView()
    {
        _scroller.Content = _canvas;
        Content = _scroller;
        _canvas.Draw += OnDraw;
        _canvas.CreateResources += (_, _) => _documents = null;
        _scroller.SizeChanged += (_, _) => Relayout();
        Unloaded += (_, _) => { _canvas.RemoveFromVisualTree(); };
    }

    public void SetPages(IReadOnlyList<SvgForDirect2D.Page> pages)
    {
        _pages = pages;
        _documents = null;
        _colors.Clear();
        Relayout();
        _scroller.ChangeView(null, 0, null, true);
    }

    /// <summary>Replaces every note color with <paramref name="colors"/>; other notes go back to black.</summary>
    public void SetColors(IReadOnlyDictionary<string, Color> colors)
    {
        foreach (var id in _colors.Keys.Where(id => !colors.ContainsKey(id)).ToList())
        {
            Apply(id, null);
            _colors.Remove(id);
        }
        foreach (var (id, color) in colors)
        {
            if (_colors.TryGetValue(id, out var old) && old == color)
            {
                continue;
            }

            _colors[id] = color;
            Apply(id, color);
        }
        _canvas.Invalidate();
    }

    /// <summary>Scrolls so page <paramref name="page"/> is visible.</summary>
    public void ShowPage(int page)
    {
        if (page < 0 || page >= _pages.Count)
        {
            return;
        }

        double top = 0;
        for (var i = 0; i < page; i++)
        {
            top += PageHeight(i);
        }

        var bottom = top + PageHeight(page);
        if (top < _scroller.VerticalOffset || bottom > _scroller.VerticalOffset + _scroller.ViewportHeight)
        {
            _scroller.ChangeView(null, top, null);
        }
    }

    private double Width0 => Math.Max(1, _scroller.ActualWidth);

    private double PageHeight(int i) => _pages[i].Width <= 0 ? 0 : Width0 * _pages[i].Height / _pages[i].Width;

    private void Relayout()
    {
        _canvas.Width = Width0;
        _canvas.Height = Math.Max(1, Enumerable.Range(0, _pages.Count).Sum(PageHeight));
        _canvas.Invalidate();
    }

    // Win2D throws E_INVALIDARG instead of returning null when the id is on another page.
    private static CanvasSvgNamedElement? Find(CanvasSvgDocument doc, string id)
    {
        try
        {
            return doc.FindElementById(id);
        }
        catch (ArgumentException)
        {
            return null;
        }
    }

    private void Apply(string id, Color? color)
    {
        if (_documents is null)
        {
            return;
        }

        foreach (var doc in _documents)
        {
            if (Find(doc, id) is not { } element)
            {
                continue;
            }

            if (color is { } c)
            {
                element.SetColorAttribute("fill", c);
                element.SetColorAttribute("stroke", c);
            }
            else
            {
                element.RemoveAttribute("fill");
                element.RemoveAttribute("stroke");
            }
        }
    }

    private void OnDraw(CanvasControl sender, CanvasDrawEventArgs args)
    {
        if (_documents is null)
        {
            _documents = [.. _pages.Select(p => CanvasSvgDocument.LoadFromXml(sender, p.Svg))];
            foreach (var (id, color) in _colors)
            {
                Apply(id, color);
            }
        }
        var ds = args.DrawingSession;
        double y = 0;
        for (var i = 0; i < _documents.Count; i++)
        {
            var h = PageHeight(i);
            ds.Transform = Matrix3x2.CreateTranslation(0, (float)y);
            ds.DrawSvg(_documents[i], new Size(Width0, h));
            y += h;
        }
        ds.Transform = Matrix3x2.Identity;
    }
}
