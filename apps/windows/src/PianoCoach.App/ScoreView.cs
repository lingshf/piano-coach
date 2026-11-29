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
    // Virtual: a long score is taller than the largest bitmap a CanvasControl can hold.
    private readonly CanvasVirtualControl _canvas = new() { ClearColor = Colors.White };
    private readonly Dictionary<string, Color> _colors = [];
    private IReadOnlyList<SvgForDirect2D.Page> _pages = [];
    private List<CanvasSvgDocument>? _documents;
    private readonly Dictionary<string, (int Page, SvgForDirect2D.MeasureBox Box)> _measureOf = [];
    private (int Page, SvgForDirect2D.MeasureBox Box)? _current;
    private double? _target;
    private bool _relayouting;
    // Every system in score order, in page-width units (a page drawn W wide puts y at y * W) from the score top.
    private List<SystemBand> _systems = [];
    private readonly Dictionary<(int Page, int System), int> _systemIndex = [];
    private double _pageWidth = 1;
    private double _left;

    /// <summary>
    /// A system's vertical extent: Top/Bottom is everything drawn for it (from the previous system's staves, or the page
    /// top, to the next system's staves, or the page bottom, where Verovio places its slurs, ornaments, dynamics, ledger
    /// lines and pedal marks); StaffTop/StaffBottom are its staff lines.
    /// </summary>
    private readonly record struct SystemBand(double Top, double Bottom, double StaffTop, double StaffBottom);

    // The drawn page width: current and next system fit the view when possible, readable (MinZoom) and not blown up
    // (MaxZoom) relative to Verovio's own size, and never wider than the view.
    private const double MinZoom = 0.6;
    private const double MaxZoom = 1.25;

    /// <summary>False while the user has scrolled away; <see cref="ResumeFollow"/> turns it back on.</summary>
    public bool Following { get; private set; } = true;

    public event EventHandler? FollowChanged;

    public Color MeasureColor { get; set; } = Color.FromArgb(0x40, 0x1E, 0x90, 0xFF);

    public ScoreView()
    {
        _scroller.Content = _canvas;
        Content = _scroller;
        _canvas.RegionsInvalidated += OnRegionsInvalidated;
        _canvas.CreateResources += (_, _) => _documents = null;
        // The zoom follows the view's size, so the old offset no longer points at the current system.
        _scroller.SizeChanged += (_, _) => { Relayout(); ScrollToCurrent(force: true); };
        _scroller.ViewChanged += OnViewChanged;
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetAutomationId(_scroller, "ScoreScroller");
        Unloaded += (_, _) => { _canvas.RemoveFromVisualTree(); };
    }

    public void SetPages(IReadOnlyList<SvgForDirect2D.Page> pages)
    {
        _pages = pages;
        _documents = null;
        _colors.Clear();
        _measureOf.Clear();
        for (var i = 0; i < pages.Count; i++)
        {
            if (pages[i].Measures is not { } boxes || pages[i].MeasureOfNote is not { } of)
            {
                continue;
            }

            foreach (var (note, m) in of)
            {
                _measureOf[note] = (i, boxes[m]);
            }

            foreach (var box in boxes)
            {
                _measureOf[box.Id] = (i, box);
            }
        }
        _current = null;
        BuildSystems();
        Relayout();
        SetFollowing(true);
        ScrollTo(0, disableAnimation: true);
    }

    /// <summary>
    /// Highlights the measure of <paramref name="noteId"/> (null clears it) and, while following, scrolls so
    /// its system and the next one are visible (R8.11).
    /// </summary>
    public void Follow(string? noteId)
    {
        (int, SvgForDirect2D.MeasureBox)? next = noteId is not null && _measureOf.TryGetValue(noteId, out var m) ? m : null;
        if (next is null && noteId is not null)
        {
            return;
        }

        if (!Equals(next, _current))
        {
            _current = next;
            _canvas.Invalidate();
        }
        ScrollToCurrent();
    }

    /// <summary>Turns following back on and (with <paramref name="jump"/>) scrolls to the current measure.</summary>
    public void ResumeFollow(bool jump = true)
    {
        SetFollowing(true);
        if (jump)
        {
            ScrollToCurrent(force: true);
        }
        else
        {
            _current = null;
            _canvas.Invalidate();
        }
    }

    private void SetFollowing(bool on)
    {
        if (Following == on)
        {
            return;
        }

        Following = on;
        FollowChanged?.Invoke(this, EventArgs.Empty);
    }

    private double PageTop(int page) => Enumerable.Range(0, page).Sum(PageHeight);

    private static double Ratio(SvgForDirect2D.Page p) => p.Width <= 0 ? 0 : p.Height / p.Width;

    private void BuildSystems()
    {
        _systems = [];
        _systemIndex.Clear();
        double offset = 0;
        for (var i = 0; i < _pages.Count; i++)
        {
            var ratio = Ratio(_pages[i]);
            var staves = (_pages[i].Measures ?? []).GroupBy(b => b.System).OrderBy(g => g.Key)
                .Select(g => (g.Key, Top: g.Min(b => b.Top), Bottom: g.Max(b => b.Bottom))).ToList();
            for (var k = 0; k < staves.Count; k++)
            {
                var top = k == 0 ? 0 : staves[k - 1].Bottom;
                var bottom = k == staves.Count - 1 ? 1 : staves[k + 1].Top;
                _systemIndex[(i, staves[k].Key)] = _systems.Count;
                _systems.Add(new SystemBand(offset + (top * ratio), offset + (bottom * ratio),
                    offset + (staves[k].Top * ratio), offset + (staves[k].Bottom * ratio)));
            }
            offset += ratio;
        }
    }

    /// <summary>The page width that fits a system and the next one (with the usual gap around them) in a view <paramref name="height"/> high.</summary>
    private double FitWidth(double height)
    {
        if (_systems.Count == 0)
        {
            return double.MaxValue;
        }
        var gaps = _systems.Zip(_systems.Skip(1), (a, b) => b.StaffTop - a.StaffBottom).Where(g => g > 0).Order().ToList();
        var gap = gaps.Count > 0 ? gaps[gaps.Count / 2] : 0.05;
        var need = _systems.Count == 1
            ? _systems[0].StaffBottom - _systems[0].StaffTop + (2 * gap)
            : _systems.Zip(_systems.Skip(1), (a, b) => b.StaffBottom - a.StaffTop + (2 * gap)).Max();
        return need <= 0 ? double.MaxValue : height / need;
    }

    private void ScrollToCurrent(bool force = false)
    {
        if (!Following || _current is null || _scroller.ViewportHeight <= 0)
        {
            ShowFollowState();
            return;
        }

        // The whole current system and, if both fit, the next one; the current system goes to the top of the view.
        var (top, currentBottom, bottom) = CurrentSpan();
        var needed = bottom - top <= _scroller.ViewportHeight ? bottom : currentBottom;
        if (!InView(top, needed) || force)
        {
            ScrollTo(top, disableAnimation: false);
        }

        ShowFollowState();
    }

    private bool InView(double top, double bottom)
    {
        var view = _scroller.VerticalOffset;
        return top >= view - 1 && bottom <= view + _scroller.ViewportHeight + 1;
    }

    // Tells UI tests where following is: the page of the current measure, whether it and the next system are in view,
    // where the whole current system is in the view (DIPs from the view's top) and how many systems' staves are in view.
    private void ShowFollowState()
    {
        var view = _scroller.VerticalOffset;
        var height = _scroller.ViewportHeight;
        var whole = _systems.Count(b => b.StaffTop * _pageWidth >= view - 1 && b.StaffBottom * _pageWidth <= view + height + 1);
        string state;
        if (_current is { } c)
        {
            var (top, currentBottom, bottom) = CurrentSpan();
            state = $"Following measure {c.Box.Id} on page {c.Page + 1} of {_pages.Count}; current and next system " +
                $"{(height > 0 && InView(top, bottom) ? "visible" : "not visible")}; current system " +
                FormattableString.Invariant($"{top - view:0}-{currentBottom - view:0} of {height:0}; {whole} systems in view");
        }
        else
        {
            state = FormattableString.Invariant($"No current measure; {whole} systems in view");
        }
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetHelpText(_scroller, state);
    }

    // Vertical span (DIPs) of everything drawn for the current measure's system, and the bottom of the next system
    // (which may start the next page; the current one's if it is the last).
    private (double Top, double CurrentBottom, double Bottom) CurrentSpan()
    {
        var c = _current!.Value;
        if (!_systemIndex.TryGetValue((c.Page, c.Box.System), out var k))
        {
            var y = PageTop(c.Page) + (c.Box.Top * PageHeight(c.Page));
            return (y, y, y);
        }
        var current = _systems[k];
        var next = k + 1 < _systems.Count ? _systems[k + 1] : current;
        return (current.Top * _pageWidth, current.Bottom * _pageWidth, next.Bottom * _pageWidth);
    }

    private void ScrollTo(double offset, bool disableAnimation)
    {
        var clamped = Math.Clamp(offset, 0, Math.Max(0, _canvas.Height - _scroller.ViewportHeight));
        _target = clamped;
        _scroller.ChangeView(null, clamped, null, disableAnimation);
    }

    private void OnViewChanged(object? sender, ScrollViewerViewChangedEventArgs e)
    {
        if (e.IsIntermediate || _relayouting)
        {
            return;
        }

        var offset = _scroller.VerticalOffset;
        ShowFollowState();
        if (_target is { } t && Math.Abs(offset - t) <= 2)
        {
            _target = null;
            return;
        }

        // The user scrolled (possibly interrupting our own scroll).
        _target = null;
        if (_current is not null)
        {
            SetFollowing(false);
        }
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

    private double PageHeight(int i) => _pageWidth * Ratio(_pages[i]);

    private void Relayout()
    {
        _relayouting = true;
        var natural = _pages.Count > 0 ? Math.Max(1, _pages.Max(p => p.Width)) : Width0;
        var fit = Math.Clamp(FitWidth(Math.Max(1, _scroller.ActualHeight)), natural * MinZoom, natural * MaxZoom);
        _pageWidth = Math.Max(1, Math.Min(Width0, fit));
        _left = Math.Max(0, (Width0 - _pageWidth) / 2);
        _canvas.Width = Width0;
        _canvas.Height = Math.Max(1, Enumerable.Range(0, _pages.Count).Sum(PageHeight));
        _canvas.Invalidate();
        _ = DispatcherQueue?.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => _relayouting = false);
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

    private void OnRegionsInvalidated(CanvasVirtualControl sender, CanvasRegionsInvalidatedEventArgs args)
    {
        foreach (var region in args.InvalidatedRegions)
        {
            using var ds = sender.CreateDrawingSession(region);
            Draw(sender, ds, region);
        }
    }

    private void Draw(CanvasVirtualControl sender, CanvasDrawingSession ds, Rect region)
    {
        if (_documents is null)
        {
            _documents = [.. _pages.Select(p => CanvasSvgDocument.LoadFromXml(sender, p.Svg))];
            foreach (var (id, color) in _colors)
            {
                Apply(id, color);
            }
        }
        if (_current is { } c)
        {
            var top = PageTop(c.Page);
            var h0 = PageHeight(c.Page);
            ds.FillRectangle(
                (float)(_left + (c.Box.Left * _pageWidth)), (float)(top + (c.Box.Top * h0)),
                (float)((c.Box.Right - c.Box.Left) * _pageWidth), (float)((c.Box.Bottom - c.Box.Top) * h0), MeasureColor);
        }
        double y = 0;
        for (var i = 0; i < _documents.Count; i++)
        {
            var h = PageHeight(i);
            if (y + h < region.Top || y > region.Bottom)
            {
                y += h;
                continue;
            }

            ds.Transform = Matrix3x2.CreateTranslation((float)_left, (float)y);
            ds.DrawSvg(_documents[i], new Size(_pageWidth, h));
            y += h;
        }
        ds.Transform = Matrix3x2.Identity;
    }
}
