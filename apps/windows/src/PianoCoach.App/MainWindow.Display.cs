using System.Text.Json;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using PianoCoach.Input;
using PianoCoach.Score;

namespace PianoCoach.App;

/// <summary>设置 › Display (docs/ux.md): the app's theme (saved for the app) and this profile's score zoom.</summary>
public sealed partial class MainWindow
{
    private static readonly ElementTheme[] Themes = [ElementTheme.Default, ElementTheme.Light, ElementTheme.Dark];
    private static readonly string[] ThemeNames = ["system", "light", "dark"];
    private bool _syncingDisplay;

    private static string DisplayFile => Path.Combine(HistoryDir, "display.json");

    private void InitDisplay()
    {
        _syncingDisplay = true;
        ThemeBox.ItemsSource = new[] { "跟随系统 · System", "浅色 · Light", "深色 · Dark" };
        ZoomDefaultBox.ItemsSource = ScoreZoom.Steps.Select(s => $"{s}%").ToList();
        var theme = TestTheme() ?? LoadTheme();
        ThemeBox.SelectedIndex = Array.IndexOf(Themes, theme);
        _syncingDisplay = false;
        ApplyTheme(theme);
        ThemeBox.SelectionChanged += (_, _) => OnThemeChanged();
        ZoomDefaultBox.SelectionChanged += (_, _) => OnZoomDefaultChanged();
    }

    // The end-to-end test shoots the dark theme.
    private static ElementTheme? TestTheme() =>
        MidiInputService.FakePianoEnabled && Environment.GetEnvironmentVariable("PIANOCOACH_THEME") == "Dark" ? ElementTheme.Dark : null;

    private static ElementTheme LoadTheme()
    {
        try
        {
            using var doc = JsonDocument.Parse(File.ReadAllText(DisplayFile));
            var name = doc.RootElement.TryGetProperty("theme", out var t) && t.ValueKind == JsonValueKind.String ? t.GetString() : null;
            var i = Array.IndexOf(ThemeNames, name);
            return i >= 0 ? Themes[i] : ElementTheme.Default;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or JsonException)
        {
            return ElementTheme.Default; // no file yet, or one that cannot be read: the system theme
        }
    }

    private void ApplyTheme(ElementTheme theme)
    {
        Root.RequestedTheme = theme;
        AppWindow.TitleBar.PreferredTheme = theme switch
        {
            ElementTheme.Light => TitleBarTheme.Light,
            ElementTheme.Dark => TitleBarTheme.Dark,
            _ => TitleBarTheme.UseDefaultAppMode,
        };
    }

    private void OnThemeChanged()
    {
        if (_syncingDisplay || ThemeBox.SelectedIndex < 0)
        {
            return;
        }

        var i = ThemeBox.SelectedIndex;
        ApplyTheme(Themes[i]);
        var temp = DisplayFile + ".tmp";
        try
        {
            Directory.CreateDirectory(HistoryDir);
            File.WriteAllText(temp, JsonSerializer.Serialize(new Dictionary<string, string> { ["theme"] = ThemeNames[i] }));
            File.Move(temp, DisplayFile, overwrite: true);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Warning, "Theme not saved", $"The theme applies now but could not be remembered: {ex.Message}");
        }
    }

    private void OnZoomDefaultChanged()
    {
        if (!_syncingDisplay && ZoomDefaultBox.SelectedIndex >= 0)
        {
            Score.SetZoom(ScoreZoom.Steps[ZoomDefaultBox.SelectedIndex]);
        }
    }

    /// <summary>Shows the score's zoom in Display (empty for a zoom between the steps, from Ctrl + wheel or pinch).</summary>
    private void SyncZoomDefaultBox()
    {
        if (ZoomDefaultBox.ItemsSource is null)
        {
            return;
        }

        _syncingDisplay = true;
        ZoomDefaultBox.SelectedIndex = ScoreZoom.Steps.ToList().IndexOf(Score.ZoomPercent);
        ZoomDefaultBox.PlaceholderText = $"{Score.ZoomPercent}%";
        _syncingDisplay = false;
    }
}
