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
        _scroller.SizeChanged += (_, _) => { Relayout(); ScrollToCurrent(); };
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

    private void ScrollToCurrent(bool force = false)
    {
        if (!Following || _current is null || _scroller.ViewportHeight <= 0)
        {
            ShowFollowState();
            return;
        }

        var (top, bottom) = CurrentSpan();
        var margin = 0.02 * Width0;
        if (!InView(top, bottom) || force)
        {
            ScrollTo(Math.Max(0, top - margin), disableAnimation: false);
        }

        ShowFollowState();
    }

    private bool InView(double top, double bottom)
    {
        var margin = 0.02 * Width0;
        var view = _scroller.VerticalOffset;
        return top - margin >= view - 1 && bottom + margin <= view + _scroller.ViewportHeight + 1;
    }

    // Tells UI tests where following is: the page of the current measure and whether it and the next system are in view.
    private void ShowFollowState()
    {
        var state = _current is { } c
            ? $"Following measure {c.Box.Id} on page {c.Page + 1} of {_pages.Count}; current and next system {(_scroller.ViewportHeight > 0 && InView(CurrentSpan().Top, CurrentSpan().Bottom) ? "visible" : "not visible")}"
            : "No current measure";
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetHelpText(_scroller, state);
    }

    // Vertical span of the current measure's system and the system after it (which may start the next page).
    private (double Top, double Bottom) CurrentSpan()
    {
        var c = _current!.Value;
        var boxes = _pages[c.Page].Measures!;
        var sys = boxes.Where(b => b.System == c.Box.System).ToList();
        var top = PageTop(c.Page) + (sys.Min(b => b.Top) * PageHeight(c.Page));
        var bottom = PageTop(c.Page) + (sys.Max(b => b.Bottom) * PageHeight(c.Page));
        var after = boxes.Where(b => b.System == c.Box.System + 1).ToList();
        if (after.Count > 0)
        {
            bottom = PageTop(c.Page) + (after.Max(b => b.Bottom) * PageHeight(c.Page));
        }
        else if (c.Page + 1 < _pages.Count && _pages[c.Page + 1].Measures is { Count: > 0 } nextPage)
        {
            var first = nextPage.Min(b => b.System);
            bottom = PageTop(c.Page + 1) + (nextPage.Where(b => b.System == first).Max(b => b.Bottom) * PageHeight(c.Page + 1));
        }

        return (top, bottom);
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

    private double PageHeight(int i) => _pages[i].Width <= 0 ? 0 : Width0 * _pages[i].Height / _pages[i].Width;

    private void Relayout()
    {
        _relayouting = true;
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
                (float)(c.Box.Left * Width0), (float)(top + (c.Box.Top * h0)),
                (float)((c.Box.Right - c.Box.Left) * Width0), (float)((c.Box.Bottom - c.Box.Top) * h0), MeasureColor);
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

            ds.Transform = Matrix3x2.CreateTranslation(0, (float)y);
            ds.DrawSvg(_documents[i], new Size(Width0, h));
            y += h;
        }
        ds.Transform = Matrix3x2.Identity;
    }
}
