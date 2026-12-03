using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using PianoCoach.Input;
using PianoCoach.Practice;
using Windows.System;

namespace PianoCoach.App;

/// <summary>
/// The focused practice screen (docs/ux.md Practice): the settings summary chip and its flyout (opening it pauses), the
/// transport bar, the report shown when a practice finishes, the keyboard that folds away while a piano is connected,
/// and the keyboard shortcuts.
/// </summary>
public sealed partial class MainWindow
{
    private bool _reportDismissed;
    private bool _settingsOpen;
    private bool _pausedForSettings;
    private bool _batchSettings;
    private bool _keyboardForPiano;
    private bool _pausedForLoss;
    private bool _pendingSetup;

    private void InitPracticeScreen() => Root.PreviewKeyDown += OnShortcut;

    private void SetImportEnabled(bool on) => ImportItem.IsEnabled = OmrImportItem.IsEnabled = SettingsImport.IsEnabled = SettingsOmrImport.IsEnabled = on;

    private void SetDemoLabel(string text, bool stop)
    {
        DemoText.Text = text;
        DemoIcon.Glyph = stop ? "\uE71A" : "\uE767";
        AutomationProperties.SetName(DemoButton, text);
    }

    /// <summary>"右手 · 第 5–12 小节 · 跟拍 75%": the practice settings in one line (the chip, 首页).</summary>
    private string SetupText()
    {
        var section = SectionCheck.IsChecked == true && !double.IsNaN(FromBox.Value) && !double.IsNaN(ToBox.Value)
            ? $"第 {FromBox.Value:0}–{ToBox.Value:0} 小节" : "整首";
        var mode = ModeBox.SelectedIndex == 1 ? $"跟拍 {(double.IsNaN(TempoBox.Value) ? 100 : TempoBox.Value):0}%" : "等待";
        return $"{HandsName(HandsBox.SelectedItem as string)} · {section} · {mode}";
    }

    private bool PracticeRunning => !_demo.Active && !PracticePaused && (_session is { Finished: false } || _tempo is { Started: true, Finished: false });

    private void RefreshPracticeChrome()
    {
        PracticeChipText.Text = SetupText();
        PendingNote.Visibility = Shown(_pendingSetup);
        AutomationProperties.SetName(PracticeChip, $"Practice settings: {PracticeChipText.Text}");
        var start = _tempo is { Started: false };
        StartButton.Visibility = Shown(start);
        PauseButton.Visibility = Shown(!start);
        var paused = PracticePaused;
        PauseIcon.Glyph = paused ? "\uE768" : "\uE769";
        AutomationProperties.SetName(PauseButton, paused ? "Resume" : "Pause");
        ToolTipService.SetToolTip(PauseButton, paused ? "继续 · Resume (Space)" : "暂停 · Pause (Space)");
        var finished = _session?.Finished == true || _tempo?.Finished == true;
        ReportOverlay.Visibility = Shown(finished && !_reportDismissed && !_demo.Active);
        if (finished)
        {
            ReportTitle.Text = _tempo is not null ? "跟拍完成 · Run complete" : "练习完成 · Practice complete";
            ReportMeasures.IsEnabled = ReportErrors().Count > 0;
        }
    }

    private IReadOnlyList<MeasureErrors> ReportErrors() =>
        _session?.Report(Now).MeasureErrors ?? _tempo?.Report(Now).MeasureErrors ?? [];

    // ---- Settings chip ----

    private void OnSettingsOpened(object sender, object e)
    {
        _settingsOpen = true;
        HoldForSettings();
    }

    /// <summary>While the settings are open, the practice is paused; closing them resumes it.</summary>
    private void HoldForSettings()
    {
        if (_settingsOpen && PracticeRunning)
        {
            PausePractice();
            PauseButton.IsChecked = true;
            _pausedForSettings = true;
            Refresh();
        }
    }

    private void OnSettingsClosed(object sender, object e)
    {
        _settingsOpen = false;
        if (!_pausedForSettings)
        {
            return;
        }

        _pausedForSettings = false;
        if (HasPractice && PracticePaused)
        {
            if (_demo.Active)
            {
                _pausedForDemo = true;
            }
            else
            {
                ResumePractice();
                PauseButton.IsChecked = false;
            }
        }

        Refresh();
    }

    private void OnSettingsDone(object sender, RoutedEventArgs e) => SettingsFlyout.Hide();

    // ---- Report ----

    /// <summary>Practises the measures with the most mistakes: the span of the worst three, or the worst one if they are far apart.</summary>
    private void OnReportMeasures(object sender, RoutedEventArgs e)
    {
        var worst = ReportErrors().OrderByDescending(m => m.Errors).ThenBy(m => m.Measure).Take(3).ToList();
        if (worst.Count == 0)
        {
            return;
        }

        var (from, to) = (worst.Min(m => m.Measure), worst.Max(m => m.Measure));
        if (to - from > 7)
        {
            from = to = worst[0].Measure;
        }

        SetSection(from, to);
    }

    private void SetSection(int from, int to)
    {
        _batchSettings = true;
        try
        {
            SectionCheck.IsChecked = true;
            FromPassBox.Value = 1;
            FromBox.Value = from;
            ToBox.Value = to;
        }
        finally
        {
            _batchSettings = false;
        }

        NewSession();
    }

    // ---- Keyboard and piano ----

    private void OnKeyboardToggle(object sender, RoutedEventArgs e) => KeyboardPanel.Visibility = Shown(KeyboardToggle.IsChecked == true);

    /// <summary>The on-screen keyboard folds away when a piano connects and comes back when it disconnects; the user can toggle it.</summary>
    private void SyncKeyboardToPiano()
    {
        var piano = _connectedDevice is { Kind: not MidiDeviceKind.ComputerKeyboard };
        PracticeDot.Fill = DeviceDot.Fill;
        AutomationProperties.SetName(PracticeDot, _connectedDevice is { } d ? $"Piano: {d}" : "Piano: not connected");
        if (piano == _keyboardForPiano)
        {
            return;
        }

        _keyboardForPiano = piano;
        KeyboardToggle.IsChecked = !piano;
        KeyboardPanel.Visibility = Shown(!piano);
        if (piano && _pausedForLoss)
        {
            _pausedForLoss = false;
            if (HasPractice && PracticePaused && !_demo.Active)
            {
                ResumePractice();
                PauseButton.IsChecked = false;
                Refresh();
            }
        }
    }

    /// <summary>The piano was lost: pause the practice (resumed when a piano connects again) and offer to reconnect it.</summary>
    private void OnPianoLost(MidiDeviceEntry device)
    {
        if (PracticeRunning)
        {
            PausePractice();
            PauseButton.IsChecked = true;
            _pausedForLoss = true;
            Refresh();
        }

        var reconnect = new Button { Content = "重新连接 · Reconnect" };
        AutomationProperties.SetAutomationId(reconnect, "NoticeReconnect");
        reconnect.Click += (_, _) =>
        {
            if (DeviceBox.Items.FirstOrDefault(i => Equals(i, device)) is { } item)
            {
                DeviceBox.SelectedItem = item;
                OnConnect(reconnect, new RoutedEventArgs());
            }
            else
            {
                ShowScreen(Screen.Settings);
            }

            Notice.IsOpen = false;
        };
        Notice.ActionButton = reconnect;
    }

    // ---- Shortcuts ----

    /// <summary>
    /// docs/ux.md shortcuts on the practice screen: Space play/pause, R restart, D demo, H hands, [ and ] the section at
    /// the current measure, Esc back. Not while typing, in a flyout, in the quick fix, or (letters) while the computer
    /// keyboard is the piano.
    /// </summary>
    private void OnShortcut(object sender, KeyRoutedEventArgs e)
    {
        if (e.Handled || _screen != Screen.Practice || _quickFix is not null || SettingsFlyout.IsOpen || PracticeMoreMenu.IsOpen
            || ViewFlyout.IsOpen || PickerPanel.Visibility == Visibility.Visible || Held(VirtualKey.Control) || Held(VirtualKey.Menu))
        {
            return;
        }

        var focused = FocusManager.GetFocusedElement(Root.XamlRoot);
        if (focused is TextBox or PasswordBox or RichEditBox or ComboBox or NumberBox)
        {
            return;
        }

        var letter = e.Key is >= VirtualKey.A and <= VirtualKey.Z;
        if (letter && _input.ConnectedKeyboard is not null)
        {
            return;
        }

        e.Handled = e.Key switch
        {
            VirtualKey.Space => TogglePlay(),
            VirtualKey.R => Run(RestartButton, () => OnRestart(this, new RoutedEventArgs())),
            VirtualKey.D => Run(DemoButton, () => OnDemo(this, new RoutedEventArgs())),
            VirtualKey.H => Run(HandsBox, () => HandsBox.SelectedIndex = (HandsBox.SelectedIndex + 1) % 3),
            (VirtualKey)219 => SectionEdge(start: true),
            (VirtualKey)221 => SectionEdge(start: false),
            VirtualKey.Escape => Run(PracticeBack, GoBack),
            _ => false,
        };

        static bool Held(VirtualKey k) =>
            Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
    }

    private static bool Run(Control control, Action action)
    {
        if (!control.IsEnabled)
        {
            return false;
        }

        action();
        return true;
    }

    private bool TogglePlay()
    {
        if (StartButton.Visibility == Visibility.Visible)
        {
            return Run(StartButton, () => OnStart(this, new RoutedEventArgs()));
        }

        if (!HasPractice || !PauseButton.IsEnabled)
        {
            return false;
        }

        PauseButton.IsChecked = !PracticePaused;
        OnPause(this, new RoutedEventArgs());
        return true;
    }

    /// <summary>[ starts the section at the current measure, ] ends it there; the other end is kept when it still fits.</summary>
    private bool SectionEdge(bool start)
    {
        var current = _session is { Finished: false } s ? s.CurrentEvent
            : _tempo is { Finished: false, NextEvent: >= 0 and var next } t ? t.Events[next] : null;
        if (current is null || _drawn.Count == 0 || !SectionCheck.IsEnabled)
        {
            return false;
        }

        var m = current.Measure;
        var on = SectionCheck.IsChecked == true && !double.IsNaN(FromBox.Value) && !double.IsNaN(ToBox.Value);
        var from = on ? (int)FromBox.Value : _drawn.Keys.Min(p => p.Measure);
        var to = on ? (int)ToBox.Value : _drawn.Keys.Max(p => p.Measure);
        if (start)
        {
            from = m;
            to = Math.Max(to, m);
        }
        else
        {
            to = m;
            from = Math.Min(from, m);
        }

        SetSection(from, to);
        return true;
    }
}
