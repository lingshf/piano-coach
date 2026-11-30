using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using PianoCoach.Practice;

namespace PianoCoach.App;

/// <summary>
/// The song library (D12, docs/ux.md "Library"): the adult browser with levels, tag and length filters, search in
/// Chinese, English or pinyin and sorting, and the kid home's shelf per level.
/// </summary>
public sealed partial class MainWindow
{
    private static readonly (PieceLength Length, string Label)[] LengthChips =
        [(PieceLength.Short, "短 Short (< 1 min)"), (PieceLength.Medium, "中 Medium (1–3 min)"), (PieceLength.Long, "长 Long (> 3 min)")];

    private string LevelName(int? level) =>
        _catalog?.Level(level) is { } l ? $"{l.Level} {l.Name.Zh} {l.Name.En}" : "未分级 Unrated";

    private static string LengthName(PieceLength length) => length switch
    {
        PieceLength.Short => "short",
        PieceLength.Medium => "medium",
        _ => "long",
    };

    /// <summary>When each score was last practised by this profile.</summary>
    private Func<Piece, DateTimeOffset?> LastPractised()
    {
        var last = _entries.GroupBy(e => e.ScoreId).ToDictionary(g => g.Key, g => g.Max(e => e.FinishedAt));
        var ids = Scores.ToDictionary(s => s.Piece, ScoreIdOf);
        return p => ids.TryGetValue(p, out var id) && last.TryGetValue(id, out var at) ? at : null;
    }

    private async void OnLibrary(object sender, RoutedEventArgs e)
    {
        var catalog = _catalog;
        var entries = Scores.ToList();
        if (catalog is null || entries.Count == 0)
        {
            return;
        }

        var search = new TextBox { Header = "Search", PlaceholderText = "中文, English or pinyin (mlh = 茉莉花)", MinWidth = 300 };
        AutomationProperties.SetAutomationId(search, "LibrarySearch");
        var level = new ComboBox { Header = "Level", MinWidth = 200 };
        level.Items.Add("All levels");
        foreach (var l in catalog.Levels)
        {
            level.Items.Add($"{l.Level} {l.Name.Zh} {l.Name.En}");
        }

        level.Items.Add("未分级 Unrated");
        level.SelectedIndex = 0;
        AutomationProperties.SetAutomationId(level, "LibraryLevel");
        var sort = new ComboBox { Header = "Sort", MinWidth = 160, ItemsSource = new[] { "Level", "Title", "Recently practised" }, SelectedIndex = 0 };
        AutomationProperties.SetAutomationId(sort, "LibrarySort");

        var tags = new HashSet<string>();
        var lengths = new HashSet<PieceLength>();
        var chips = new StackPanel { Spacing = 6 };
        void AddChipRow(string label, IEnumerable<(string Id, string Text, Action<bool> Toggle)> values)
        {
            var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 6 };
            row.Children.Add(new TextBlock { Text = label, VerticalAlignment = VerticalAlignment.Center, MinWidth = 110, Opacity = 0.8 });
            foreach (var (id, text, toggle) in values)
            {
                var chip = new ToggleButton { Content = text, CornerRadius = new CornerRadius(14), Padding = new Thickness(10, 3, 10, 4) };
                AutomationProperties.SetAutomationId(chip, id);
                chip.Checked += (_, _) => toggle(true);
                chip.Unchecked += (_, _) => toggle(false);
                row.Children.Add(chip);
            }

            chips.Children.Add(new ScrollViewer
            {
                Content = row,
                HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
                HorizontalScrollMode = ScrollMode.Enabled,
                VerticalScrollMode = ScrollMode.Disabled,
                VerticalScrollBarVisibility = ScrollBarVisibility.Disabled,
            });
        }

        var list = new ListView { SelectionMode = ListViewSelectionMode.Single, IsItemClickEnabled = true, Height = 340 };
        AutomationProperties.SetAutomationId(list, "LibraryList");
        var count = new TextBlock { Opacity = 0.8 };
        AutomationProperties.SetAutomationId(count, "LibraryCount");
        var byPiece = entries.ToDictionary(s => s.Piece);
        var lastPractised = LastPractised();

        void Refresh()
        {
            var filter = new LibraryFilter(
                level.SelectedIndex switch { <= 0 => null, var i when i > catalog.Levels.Count => 0, var i => catalog.Levels[i - 1].Level },
                tags, lengths, search.Text);
            var shown = LibraryBrowse.Sort(LibraryBrowse.Apply(catalog, byPiece.Keys, filter), (LibrarySort)Math.Max(0, sort.SelectedIndex), lastPractised).ToList();
            list.Items.Clear();
            foreach (var piece in shown)
            {
                list.Items.Add(LibraryRow(piece, byPiece[piece]));
            }

            count.Text = shown.Count == 0 ? "No pieces match. Clear a filter or the search." : $"{shown.Count} of {byPiece.Count} pieces";
        }

        foreach (var facet in catalog.Facets)
        {
            AddChipRow($"{facet.Label.Zh} {facet.Label.En}", facet.Values.Select(v => ($"Tag-{v.Key}", $"{v.Value.Zh} {v.Value.En}",
                (Action<bool>)(on => { _ = on ? tags.Add(v.Key) : tags.Remove(v.Key); Refresh(); }))));
        }

        AddChipRow("长度 Length", LengthChips.Select(c => ($"Length-{c.Length}", c.Label,
            (Action<bool>)(on => { _ = on ? lengths.Add(c.Length) : lengths.Remove(c.Length); Refresh(); }))));

        search.TextChanged += (_, _) => Refresh();
        level.SelectionChanged += (_, _) => Refresh();
        sort.SelectionChanged += (_, _) => Refresh();
        var dialog = new ContentDialog
        {
            XamlRoot = Root.XamlRoot,
            Title = "📚 曲库 · Library",
            PrimaryButtonText = "Open",
            CloseButtonText = "Close",
            DefaultButton = ContentDialogButton.Primary,
            IsPrimaryButtonEnabled = false,
            Content = new StackPanel
            {
                Spacing = 10,
                Children =
                {
                    new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12, Children = { search, level, sort } },
                    chips, count, list,
                },
            },
        };
        dialog.Resources["ContentDialogMaxWidth"] = 1000.0;
        dialog.Resources["ContentDialogMaxHeight"] = 900.0;
        list.SelectionChanged += (_, _) => dialog.IsPrimaryButtonEnabled = list.SelectedItem is not null;
        ScoreEntry? chosen = null;
        list.ItemClick += (_, a) =>
        {
            chosen = (a.ClickedItem as FrameworkElement)?.Tag as ScoreEntry;
            dialog.Hide();
        };
        Refresh();
        var result = await dialog.ShowAsync();
        chosen ??= result == ContentDialogResult.Primary ? (list.SelectedItem as FrameworkElement)?.Tag as ScoreEntry : null;
        if (chosen is not null && !_closed)
        {
            ScoreBox.SelectedItem = chosen;
        }
    }

    /// <summary>A list row: English title large, Chinese under it, the composer, and level, key, metre and length.</summary>
    private StackPanel LibraryRow(Piece piece, ScoreEntry entry)
    {
        var secondary = (Brush)Application.Current.Resources["TextFillColorSecondaryBrush"];
        var panel = new StackPanel { Spacing = 1, Padding = new Thickness(0, 4, 0, 6), Tag = entry };
        panel.Children.Add(new TextBlock { Text = piece.Title.En, FontSize = 16, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold });
        if (piece.Title.Zh != piece.Title.En)
        {
            panel.Children.Add(new TextBlock { Text = piece.Title.Zh, Foreground = secondary });
        }

        var composer = piece.Composer.En.Length == 0 ? "" : piece.Composer.Zh.Length > 0 && piece.Composer.Zh != piece.Composer.En
            ? $"{piece.Composer.En} · {piece.Composer.Zh}" : piece.Composer.En;
        var parts = new List<string> { LevelName(piece.Level) };
        parts.AddRange(new[] { piece.Key, piece.Metre }.Where(p => p.Length > 0));
        if (!entry.Imported || piece.DurationSeconds > 0)
        {
            parts.Add(LengthName(piece.Length));
        }

        if (entry.Imported || piece.Source == "private")
        {
            parts.Add(entry.Imported ? "imported" : "private");
        }

        var details = string.Join(" · ", parts);
        panel.Children.Add(new TextBlock { Text = composer.Length > 0 ? $"{composer}   ·   {details}" : details, FontSize = 12, Foreground = secondary });
        AutomationProperties.SetName(panel, $"{entry.Both} — {(composer.Length > 0 ? composer + " — " : "")}{details}");
        return panel;
    }

    /// <summary>
    /// The kid home's shelves: one per level from 启蒙 upwards, then 未分级 Unrated, without the levels the parent hid for
    /// this profile; opens at <see cref="LibraryBrowse.StartLevel"/> of what is shown.
    /// </summary>
    private void FillShelves()
    {
        Shelf.Children.Clear();
        var byPiece = Scores.ToDictionary(s => s.Piece);
        int Best(Piece p) => Stars.Best(_entries, ScoreIdOf(byPiece[p]));
        var shelves = LibraryBrowse.Shelves(byPiece.Keys, _profile?.Hidden);
        var start = LibraryBrowse.StartLevel(shelves.SelectMany(s => s.Pieces), Best);
        FrameworkElement? startHeader = null;
        foreach (var (level, pieces) in shelves)
        {
            var name = _catalog?.Level(level) is { } l ? $"{l.Level} {l.Name.Zh} · {l.Name.En}" : "未分级 · Unrated";
            var header = new TextBlock { Text = name, FontSize = 24, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Margin = new Thickness(8, 12, 0, 0) };
            AutomationProperties.SetAutomationId(header, level is { } n ? $"ShelfLevel{n}" : "ShelfUnrated");
            AutomationProperties.SetHeadingLevel(header, Microsoft.UI.Xaml.Automation.Peers.AutomationHeadingLevel.Level2);
            Shelf.Children.Add(header);
            if (level == start)
            {
                startHeader = header;
            }

            var grid = new VariableSizedWrapGrid { Orientation = Orientation.Horizontal, ItemWidth = 250, ItemHeight = 150 };
            foreach (var piece in pieces)
            {
                grid.Children.Add(ShelfCard(byPiece[piece], Stars.Text(Best(piece))));
            }

            Shelf.Children.Add(grid);
        }

        if (startHeader is not null)
        {
            ShelfScroll.UpdateLayout();
            var top = startHeader.TransformToVisual(Shelf).TransformPoint(default).Y;
            ShelfScroll.ChangeView(null, top, null, disableAnimation: true);
        }
    }

    /// <summary>A big kid card: Chinese title large, English under it, best stars.</summary>
    private Button ShelfCard(ScoreEntry score, string stars)
    {
        var title = score.Piece.Title;
        var content = new StackPanel { Spacing = 4 };
        content.Children.Add(new TextBlock { Text = title.Zh, FontSize = 22, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap, MaxLines = 2 });
        if (title.En != title.Zh)
        {
            content.Children.Add(new TextBlock { Text = title.En, FontSize = 14, TextWrapping = TextWrapping.Wrap, MaxLines = 1, TextTrimming = TextTrimming.CharacterEllipsis });
        }

        content.Children.Add(new TextBlock { Text = stars, FontSize = 28, Foreground = (Brush)Application.Current.Resources["PcStarBrush"] });
        var card = new Button
        {
            Style = (Style)Application.Current.Resources["PcKidButton"],
            Margin = new Thickness(8),
            HorizontalAlignment = HorizontalAlignment.Stretch,
            VerticalAlignment = VerticalAlignment.Stretch,
            HorizontalContentAlignment = HorizontalAlignment.Left,
            Tag = score,
            Content = content,
        };
        AutomationProperties.SetName(card, $"{(title.En != title.Zh ? $"{title.Zh} {title.En}" : title.Zh)} {stars}");
        if (score.Attribution is { } attribution)
        {
            ToolTipService.SetToolTip(card, attribution);
        }

        AutomationProperties.SetAutomationId(card, "ShelfCard");
        card.Click += OnShelfCard;
        return card;
    }
}
