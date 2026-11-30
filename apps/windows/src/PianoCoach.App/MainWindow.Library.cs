using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Media;
using PianoCoach.Practice;

namespace PianoCoach.App;

/// <summary>
/// The song library (D12, docs/ux.md "Library"): levels, tag and length filters, search in Chinese,
/// English or pinyin, and sorting.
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

    private IEnumerable<ScoreEntry> Scores => ScoreBox.Items.OfType<ScoreEntry>();
}
