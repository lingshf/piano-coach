using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using PianoCoach.Practice;
using PianoCoach.Score;
using Windows.System;

namespace PianoCoach.App;

/// <summary>Score zoom: − / % / + buttons, Ctrl −/+/0, Ctrl + wheel and pinch (in <see cref="ScoreView"/>); remembered per profile.</summary>
public sealed partial class MainWindow
{
    private static string ZoomFile => Path.Combine(HistoryDir, "zoom.json");

    private Dictionary<string, int>? _zoomByProfile;
    private bool _applyingProfileZoom;

    private void InitZoom()
    {
        Score.ZoomChanged += (_, _) => OnScoreZoomChanged();
        Root.PreviewKeyDown += OnZoomKey;
        UpdateZoomButtons();
    }

    /// <summary>Puts on the zoom <paramref name="p"/> last used (100% the first time).</summary>
    private void ApplyProfileZoom(Profile p)
    {
        if (_zoomByProfile is null)
        {
            try
            {
                _zoomByProfile = ScoreZoom.Parse(File.Exists(ZoomFile) ? File.ReadAllText(ZoomFile) : null);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                _zoomByProfile = [];
            }
        }

        _applyingProfileZoom = true;
        try
        {
            Score.SetZoom(_zoomByProfile.GetValueOrDefault(p.Id, ScoreZoom.Default));
        }
        finally
        {
            _applyingProfileZoom = false;
        }
        UpdateZoomButtons();
    }

    private void OnScoreZoomChanged()
    {
        UpdateZoomButtons();
        if (_applyingProfileZoom || _profile is not { } p || _zoomByProfile is null)
        {
            return;
        }

        _zoomByProfile[p.Id] = Score.ZoomPercent;
        try
        {
            // A few bytes, written in order on the UI thread so the last zoom is the one kept.
            Directory.CreateDirectory(HistoryDir);
            File.WriteAllText(ZoomFile, ScoreZoom.Serialize(_zoomByProfile));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // Not remembered this time; the zoom itself still applies.
        }
    }

    private void UpdateZoomButtons()
    {
        var zoom = Score.ZoomPercent;
        ZoomResetButton.Content = $"{zoom}%";
        Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(ZoomResetButton, $"Zoom {zoom}%, reset to 100%");
        ZoomOutButton.IsEnabled = zoom > ScoreZoom.Min;
        ZoomInButton.IsEnabled = zoom < ScoreZoom.Max;
    }

    private void OnZoomOut(object sender, RoutedEventArgs e) => Score.SetZoom(ScoreZoom.Out(Score.ZoomPercent));

    private void OnZoomIn(object sender, RoutedEventArgs e) => Score.SetZoom(ScoreZoom.In(Score.ZoomPercent));

    private void OnZoomReset(object sender, RoutedEventArgs e) => Score.SetZoom(ScoreZoom.Default);

    // Ctrl + / Ctrl − zoom by a step, Ctrl 0 goes back to 100% (the systems always fill the width).
    private void OnZoomKey(object sender, Microsoft.UI.Xaml.Input.KeyRoutedEventArgs e)
    {
        if (!Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Control).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down)
            || Microsoft.UI.Xaml.Input.FocusManager.GetFocusedElement(Root.XamlRoot) is TextBox or PasswordBox or RichEditBox)
        {
            return;
        }

        int? zoom = e.Key switch
        {
            VirtualKey.Add or (VirtualKey)187 => ScoreZoom.In(Score.ZoomPercent),
            VirtualKey.Subtract or (VirtualKey)189 => ScoreZoom.Out(Score.ZoomPercent),
            VirtualKey.Number0 or VirtualKey.NumberPad0 => ScoreZoom.Default,
            _ => null,
        };
        if (zoom is { } z)
        {
            Score.SetZoom(z);
            e.Handled = true;
        }
    }
}
