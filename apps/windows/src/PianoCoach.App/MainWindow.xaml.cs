using System.Diagnostics;
using System.Diagnostics.CodeAnalysis;
using System.Globalization;
using System.Text;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using PianoCoach.Input;
using PianoCoach.Playback;
using PianoCoach.Practice;
using PianoCoach.Score;
using Windows.Storage.Pickers;
using Windows.UI;

namespace PianoCoach.App;

/// <summary>UI context: shows state and sends commands. All judging is done by <see cref="PracticeSession"/> (D1).</summary>
[SuppressMessage("Design", "CA1001", Justification = "A WinUI window is not disposed; its Closed handler disposes these fields.")]
public sealed partial class MainWindow : Window
{
    private static readonly Color CurrentColor = Color.FromArgb(255, 0, 120, 215);
    private static readonly Color DemoColor = Colors.DarkOrange;
    private static readonly Color MatchedKey = Colors.LightGreen;
    private static readonly Color ExpectedKey = Color.FromArgb(255, 150, 200, 255);
    private static readonly Color WrongKey = Color.FromArgb(255, 235, 80, 80);

    private readonly Stopwatch _clock = Stopwatch.StartNew();
    private readonly MidiInputService _input = new();
    private readonly DemoPlayer _demo;
    private readonly HashSet<string> _demoNotes = [];
    private readonly HashSet<int> _demoPitches = [];
    private readonly Dictionary<PracticeEvent, ExpectedEvent> _drawn = new(ReferenceEqualityComparer.Instance);

    private readonly ScoreSelection<ScoreDocument> _selection = new();
    private ScoreLoader? _loader;
    private ScoreDocument? _score;
    private PracticeSession? _session;
    private int? _lastWrong;
    private int _receivedNotes;
    private bool _pausedForDemo;

    public MainWindow()
    {
        InitializeComponent();
        AppWindow.Resize(new Windows.Graphics.SizeInt32(1400, 900));
        _demo = new DemoPlayer(
            async () => new MirroredDemoOutput(
                MidiInputService.FakePianoEnabled ? new SilentDemoOutput() : await SynthOutput.OpenAsync(),
                () => _input.ConnectedFakePiano is { } fake ? new FakePianoDemoOutput(fake) : null),
            action => DispatcherQueue.TryEnqueue(() => action()));
        _demo.ActionPlayed += OnDemoAction;
        _demo.Stopped += OnDemoStopped;
        _demo.Failed += ex => Show(InfoBarSeverity.Error, "Demo stopped", ex.Message);
        _ = _demo.WarmUp();
        _input.NoteReceived += (connection, n) => DispatcherQueue.TryEnqueue(() => OnMidiNote(connection, n));
        _input.ConnectionLost += d => DispatcherQueue.TryEnqueue(() => OnDeviceLost(d));
        Keyboard.NotePressed += OnPlayed;
        _input.FakeScript = FakeScript;
        Closed += (_, _) =>
        {
            _selection.Close();
            _demo.Dispose();
            _input.Dispose();
            _loader?.Dispose();
        };
        LoadScoreList();
    }

    private long Now => _clock.ElapsedMilliseconds;

    // ---- Score ----

    private void LoadScoreList()
    {
        var verovioDir = Path.Combine(AppContext.BaseDirectory, "verovio");
        try
        {
            VerovioToolkit.UseLibraryFrom(verovioDir);
            _loader = new ScoreLoader(new VerovioToolkit(Path.Combine(verovioDir, "data")));
        }
        catch (Exception e) when (e is DllNotFoundException or InvalidOperationException or EntryPointNotFoundException)
        {
            Show(InfoBarSeverity.Error, "Verovio is missing", $"verovio.dll was not found in {verovioDir}. Build it with native\\build-verovio.ps1.");
            return;
        }
        var dir = Path.Combine(AppContext.BaseDirectory, "Scores");
        foreach (var file in Directory.EnumerateFiles(dir, "*.musicxml").Order())
        {
            ScoreBox.Items.Add(new ScoreEntry(Path.GetFileNameWithoutExtension(file), file, false));
        }

        if (ScoreBox.Items.Count > 0)
        {
            ScoreBox.SelectedIndex = 0;
        }

        ImportButton.IsEnabled = true;
        _ = AddImportedScoresAsync();
    }

    /// <summary>A score in the picker: bundled with the app, or imported by the user into <see cref="ImportedScoresDir"/>.</summary>
    private sealed record ScoreEntry(string Title, string Path, bool Imported)
    {
        public override string ToString() => Imported ? $"{Title} (imported)" : Title;
    }

    /// <summary>%LOCALAPPDATA%\PianoCoach\Scores; in test mode (fake piano) PIANOCOACH_SCORES_DIR can point it at a scratch folder.</summary>
    private static string ImportedScoresDir { get; } =
        MidiInputService.FakePianoEnabled && Environment.GetEnvironmentVariable("PIANOCOACH_SCORES_DIR") is { Length: > 0 } dir
            ? dir
            : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "PianoCoach", "Scores");

    private async Task AddImportedScoresAsync()
    {
        try
        {
            var files = await Task.Run(() => Directory.Exists(ImportedScoresDir)
                ? Directory.EnumerateFiles(ImportedScoresDir, "*." + ScoreImport.Extension).Order(StringComparer.OrdinalIgnoreCase).ToList()
                : []);
            foreach (var file in files)
            {
                ScoreBox.Items.Add(new ScoreEntry(Path.GetFileNameWithoutExtension(file), file, true));
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Warning, "Could not list your imported scores", e.Message);
        }
    }

    private async void OnImport(object sender, RoutedEventArgs e)
    {
        if (_loader is null)
        {
            return;
        }

        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary };
        foreach (var type in new[] { ".musicxml", ".xml", ".mxl" })
        {
            picker.FileTypeFilter.Add(type);
        }

        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        var file = await picker.PickSingleFileAsync();
        if (file is null)
        {
            return;
        }

        ImportButton.IsEnabled = false;
        try
        {
            var text = await Task.Run(async () =>
            {
                using var stream = await file.OpenStreamForReadAsync();
                return ScoreImport.MusicXml(ScoreImport.ReadBounded(stream));
            });

            // Check that Verovio can read it and that it has notes to practise before keeping a copy.
            var check = await _loader.LoadAsync(text);
            if (!check.Timeline.ExpectedEvents(Hands.Both).Any())
            {
                throw new FormatException("The score has no notes to practise.");
            }

            var path = await Task.Run(() => ScoreImport.Store(ImportedScoresDir, file.Name, text));
            var entry = new ScoreEntry(Path.GetFileNameWithoutExtension(path), path, true);
            ScoreBox.Items.Add(entry);
            ScoreBox.SelectedItem = entry;
            Show(InfoBarSeverity.Success, "Score imported", $"\"{file.Name}\" is now in the score list.");
        }
        catch (Exception ex) when (ex is ScoreImportException or FormatException or IOException or UnauthorizedAccessException or ObjectDisposedException)
        {
            Show(InfoBarSeverity.Error, $"Could not import \"{file.Name}\"", ex.Message);
        }
        finally
        {
            ImportButton.IsEnabled = true;
        }
    }

    private async void OnDeleteScore(object sender, RoutedEventArgs e)
    {
        if (ScoreBox.SelectedItem is not ScoreEntry { Imported: true } entry)
        {
            return;
        }

        var confirm = new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            Title = $"Delete \"{entry.Title}\"?",
            Content = "This removes your imported copy from Piano Coach. The original file is not touched.",
            PrimaryButtonText = "Delete",
            CloseButtonText = "Cancel",
            DefaultButton = ContentDialogButton.Close,
        };
        if (await confirm.ShowAsync() != ContentDialogResult.Primary)
        {
            return;
        }

        try
        {
            await Task.Run(() => File.Delete(entry.Path));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Error, $"Could not delete \"{entry.Title}\"", ex.Message);
            return;
        }

        ScoreBox.Items.Remove(entry);
        if (ScoreBox.SelectedItem is null && ScoreBox.Items.Count > 0)
        {
            ScoreBox.SelectedIndex = 0;
        }
    }

    private async void OnScoreChanged(object sender, SelectionChangedEventArgs e)
    {
        var entry = ScoreBox.SelectedItem as ScoreEntry;
        DeleteScoreButton.IsEnabled = entry?.Imported == true;
        if (_loader is not { } loader || entry is null)
        {
            return;
        }

        if (!Equals(entry, _selection.CurrentKey))
        {
            _demo.Stop();
        }

        // The current score and its practice stay as they are until the new one has loaded; input and settings wait.
        try
        {
            var select = _selection.SelectAsync(entry, async () =>
            {
                var xml = await Task.Run(() => File.ReadAllText(entry.Path));
                var doc = await loader.LoadAsync(xml);
                return doc.Timeline.ExpectedEvents(Hands.Both).Any() ? doc : throw new FormatException("The score has no notes to practise.");
            });
            SetLoading(_selection.Loading);
            if (await select == SelectOutcome.Loaded)
            {
                CommitScore(_selection.Current!);
            }
        }
        catch (Exception ex) when (ex is FormatException or IOException or UnauthorizedAccessException or ObjectDisposedException)
        {
            Show(InfoBarSeverity.Error, $"Could not load \"{entry.Title}\"", ex.Message);
            ScoreBox.SelectedItem = _selection.CurrentKey; // back to the score that is still loaded
        }
        finally
        {
            SetLoading(_selection.Loading);
        }
    }

    private void CommitScore(ScoreDocument score)
    {
        _score = score;
        Score.SetPages(_score.Pages);
        var last = _score.Timeline.ExpectedEvents(Hands.Both).Max(ev => ev.Measure);
        FromBox.Maximum = ToBox.Maximum = last;
        ToBox.Value = last;
        FromBox.Value = 1;
        NewSession();
    }

    /// <summary>While another score loads, notes are not graded and practice settings cannot change.</summary>
    private void SetLoading(bool loading)
    {
        foreach (var control in new Control[] { HandsBox, SectionCheck, FromBox, ToBox, GoalBox, RestartButton, DemoButton })
        {
            control.IsEnabled = !loading;
        }

        PauseButton.IsEnabled = !loading && !_demo.Active;
        if (loading)
        {
            ProgressText.Text = $"Loading {(_selection.PendingKey as ScoreEntry)?.Title}…";
        }
        else
        {
            Refresh();
        }
    }
    // ---- Practice ----

    private Hands SelectedHands => HandsBox.SelectedIndex switch { 1 => Hands.Right, 2 => Hands.Left, _ => Hands.Both };

    private void OnSettingsChanged(object sender, object e)
    {
        if (!_selection.Loading)
        {
            NewSession();
        }
    }

    private const string NothingToPractice = "Nothing to practice";

    private void NewSession()
    {
        if (_score is null)
        {
            return;
        }

        _drawn.Clear();
        var events = new List<PracticeEvent>();
        foreach (var ev in _score.Timeline.ExpectedEvents(SelectedHands))
        {
            var pe = new PracticeEvent(ev.Measure, ev.Beat, ev.Pitches);
            _drawn[pe] = ev;
            events.Add(pe);
        }
        var section = SectionCheck.IsChecked == true && !double.IsNaN(FromBox.Value) && !double.IsNaN(ToBox.Value)
            ? new Section((int)FromBox.Value, (int)ToBox.Value)
            : null;
        var goal = double.IsNaN(GoalBox.Value) ? PracticeSession.DefaultGoal : (int)GoalBox.Value;
        try
        {
            _session = new PracticeSession(events, section, goal);
            if (Notice.Title == NothingToPractice)
            {
                Notice.IsOpen = false;
            }
        }
        catch (ArgumentException ex)
        {
            _session = null;
            Show(InfoBarSeverity.Warning, NothingToPractice, ex.Message);
        }
        ResetPracticeView();
    }

    private void OnRestart(object sender, RoutedEventArgs e)
    {
        _session?.Restart();
        ResetPracticeView();
    }

    private void ResetPracticeView()
    {
        _lastWrong = null;
        _pausedForDemo = false;
        PauseButton.IsChecked = false;
        PauseButton.Content = "Pause";
        LastResultText.Text = "";
        HoldForDemo();
        Refresh();
    }

    /// <summary>While a demo is starting or playing, practice ignores notes and its active time does not run.</summary>
    private void HoldForDemo()
    {
        if (_demo.Active && _session is { Paused: false } s)
        {
            s.Pause(Now);
            _pausedForDemo = true;
        }
        PauseButton.IsEnabled = !_demo.Active;
    }

    private void ReleaseFromDemo()
    {
        if (_pausedForDemo)
        {
            _session?.Resume(Now);
            _pausedForDemo = false;
        }
        PauseButton.IsEnabled = true;
    }

    private void OnPause(object sender, RoutedEventArgs e)
    {
        if (_session is null)
        {
            return;
        }

        if (PauseButton.IsChecked == true)
        {
            _session.Pause(Now);
        }
        else
        {
            _session.Resume(Now);
        }

        PauseButton.Content = _session.Paused ? "Resume" : "Pause";
        Refresh();
    }

    private void OnMidiNote(int connection, NoteMessage note)
    {
        if (!_input.IsCurrent(connection))
        {
            return; // R2.3: queued from a connection that was closed, switched or lost
        }
        Keyboard.SetDown(note.Pitch, note.IsPlayedNote);
        if (note.IsPlayedNote)
        {
            _receivedNotes++;
            MidiActivity.Text = $"Receiving: {_receivedNotes} note{(_receivedNotes == 1 ? "" : "s")}, last {NoteName(note.Pitch)} (velocity {note.Velocity})";
            OnPlayed(note.Pitch);
        }
    }

    /// <summary>One played note from the piano or the on-screen keyboard: the same path for both (D1).</summary>
    private void OnPlayed(int pitch)
    {
        if (_session is null || _demo.Active || _selection.Loading)
        {
            return;
        }

        var result = _session.Play(pitch, Now);
        _lastWrong = result == GradeResult.Wrong ? pitch : null;
        LastResultText.Text = result switch
        {
            GradeResult.Wrong => $"Wrong note: {NoteName(pitch)}",
            GradeResult.PassCompleted => "Pass done. Back to the start of the section.",
            GradeResult.GoalReached => $"Goal reached: {_session.Goal} clean passes in a row!",
            GradeResult.PassLimitReached => $"Stopped after {PracticeSession.PassLimit} passes.",
            GradeResult.Ignored => _session.Paused ? "Paused." : LastResultText.Text,
            _ => "",
        };
        if (result is GradeResult.GoalReached)
        {
            Show(InfoBarSeverity.Success, "Goal reached", LastResultText.Text);
        }

        Refresh();
    }

    private void Refresh()
    {
        UpdateHighlights();
        if (_session is null)
        {
            ProgressText.Text = "";
            ReportText.Text = "";
            return;
        }
        var cur = _session.Finished ? null : _session.CurrentEvent;
        ProgressText.Text = (cur is null ? $"Finished · clean streak {_session.Streak}/{_session.Goal}" : $"Pass {_session.Pass} in progress · clean streak {_session.Streak}/{_session.Goal}") +
            (cur is null ? "" : $" · measure {cur.Measure}, beat {cur.Beat:0.##}: {string.Join(" ", cur.Pitches.Select(NoteName))}") +
            (_session.Paused ? " · paused" : "");
        ReportText.Text = FormatReport(_session.Report(Now));
    }

    private void UpdateHighlights()
    {
        var notes = new Dictionary<string, Color>();
        var keys = new Dictionary<int, Color>();
        if (_demo.Active)
        {
            foreach (var id in _demoNotes)
            {
                notes[id] = DemoColor;
            }

            foreach (var p in _demoPitches)
            {
                keys[p] = DemoColor;
            }
        }
        else if (_session is { Finished: false } s)
        {
            var ev = _drawn[s.CurrentEvent];
            foreach (var id in ev.NoteIds)
            {
                notes[id] = CurrentColor;
            }

            foreach (var p in ev.Pitches)
            {
                keys[p] = s.MatchedPitches.Contains(p) ? MatchedKey : ExpectedKey;
            }

            if (_lastWrong is { } w)
            {
                keys[w] = WrongKey;
            }

            if (_score is not null && ev.NoteIds.Count > 0)
            {
                Score.ShowPage(_score.PageOf(ev.NoteIds[0]));
            }
        }
        Score.SetColors(notes);
        Keyboard.SetColors(keys);
    }

    private static string FormatReport(PracticeReport r)
    {
        var sb = new StringBuilder();
        sb.AppendLine(CultureInfo.CurrentCulture, $"Events     {r.CompletedEvents} done, {r.FirstTryEvents} first try (of {r.TotalEvents} per pass)");
        sb.AppendLine(CultureInfo.CurrentCulture, $"Accuracy   {r.Accuracy:P0}");
        sb.AppendLine(CultureInfo.CurrentCulture, $"Wrong      {r.WrongNoteCount}");
        sb.AppendLine(CultureInfo.CurrentCulture, $"Time       {TimeSpan.FromMilliseconds(r.ElapsedMs):m\\:ss}");
        sb.AppendLine(CultureInfo.CurrentCulture, $"Streak     {r.Streak}{(r.GoalReached ? " (goal reached)" : "")}");
        if (r.Passes.Count > 0)
        {
            sb.AppendLine(CultureInfo.CurrentCulture, $"Passes     {r.Passes.Count} finished, {r.Passes.Count(p => p.Clean)} clean");
            var shown = r.Passes.Select((p, i) => (Number: i + 1, Pass: p)).TakeLast(10);
            foreach (var (number, p) in shown)
            {
                sb.AppendLine(CultureInfo.CurrentCulture, $"  pass {number}: {(p.Clean ? "clean" : $"{p.WrongNotes} wrong note{(p.WrongNotes == 1 ? "" : "s")}")}");
            }
        }

        if (r.MeasureErrors.Count > 0)
        {
            sb.AppendLine().AppendLine("Errors by measure");
            foreach (var m in r.MeasureErrors.OrderByDescending(m => m.Errors).ThenBy(m => m.Measure))
            {
                sb.AppendLine(CultureInfo.CurrentCulture, $"  m{m.Measure,-4} {new string('■', Math.Min(m.Errors, 20))} {m.Errors}");
            }
        }
        if (r.WrongNotes.Count > 0)
        {
            sb.AppendLine().AppendLine("Last wrong notes");
            foreach (var w in r.WrongNotes.TakeLast(15).Reverse())
            {
                sb.AppendLine(CultureInfo.CurrentCulture, $"  pass {w.Pass} m{w.Measure} b{w.Beat:0.##}: played {NoteName(w.Played)}, wanted {string.Join(" ", w.Expected.Select(NoteName))}");
            }
        }
        return sb.ToString();
    }

    private static readonly string[] Names = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"];

    private static string NoteName(int pitch) => Names[pitch % 12] + (pitch / 12 - 1);

    // ---- Demo playback ----

    private async void OnDemo(object sender, RoutedEventArgs e)
    {
        if (_demo.Active)
        {
            _demo.Stop();
            return;
        }
        if (_score is null)
        {
            return;
        }
        var speed = SpeedBox.SelectedIndex switch { 0 => 0.5, 1 => 0.75, _ => 1.0 };
        var start = _demo.StartAsync(new DemoPlan(_score.Timeline.PlaybackNotes(), speed, SelectedHands));
        DemoButton.Content = "■ Cancel demo";
        LastResultText.Text = "Starting the demo… Practice waits until it stops.";
        HoldForDemo();
        Refresh();
        try
        {
            if (await start && _demo.Active)
            {
                DemoButton.Content = "■ Stop demo";
                LastResultText.Text = "Demo playing. Practice waits until it stops.";
            }
        }
        catch (Exception ex) when (ex is InvalidOperationException or UnauthorizedAccessException or System.Runtime.InteropServices.COMException)
        {
            Show(InfoBarSeverity.Error, "Demo unavailable", ex.Message);
        }
    }

    private void OnDemoAction(DemoAction a)
    {
        switch (a.Kind)
        {
            case DemoActionKind.NoteOn:
                _demoNotes.UnionWith(a.NoteIds);
                _demoPitches.Add(a.Pitch);
                if (_score is not null && a.NoteIds.Count > 0)
                {
                    Score.ShowPage(_score.PageOf(a.NoteIds[0]));
                }

                break;
            case DemoActionKind.NoteOff:
                _demoNotes.ExceptWith(a.NoteIds);
                _demoPitches.Remove(a.Pitch);
                break;
        }
        UpdateHighlights();
    }

    private void OnDemoStopped()
    {
        _demoNotes.Clear();
        _demoPitches.Clear();
        DemoButton.Content = "▶ Demo";
        LastResultText.Text = "";
        ReleaseFromDemo();
        Refresh();
        if (_input.ConnectedFakePiano is { } fake)
        {
            MidiActivity.Text = $"Demo-out: the fake piano received {fake.Received.Count} MIDI messages.";
        }
    }

    /// <summary>What a fake piano plays: the current session's events for every pass to the goal, with one wrong note in the first pass.</summary>
    private IReadOnlyList<FakeStep> FakeScript(bool loseAtEnd)
    {
        if (_session is null || _session.Events.Count == 0)
        {
            return loseAtEnd ? [new FakeStep(1000, FakeStepKind.Lose)] : [];
        }

        var events = _session.Events.Select(ev => ev.Pitches).ToList();
        var wrongAt = Math.Min(1, events.Count - 1);
        var wrong = Enumerable.Range(1, 12).Select(d => events[wrongAt].Max() + d).First(p => !events[wrongAt].Contains(p));
        // The first pass has a wrong note, so reaching the goal of clean passes in a row takes one more pass.
        return FakePiano.PlayThrough(events, _session.Goal + 1, wrongAt, wrong, loseAtEnd);
    }

    // ---- Input devices (D5: explicit choice, lost devices are reported, never swapped) ----

    private async void OnRefreshDevices(object sender, RoutedEventArgs e)
    {
        RefreshButton.IsEnabled = false;
        if (MidiInputService.FakePianoEnabled)
        {
            DeviceBox.ItemsSource = MidiInputService.FakeDevices();
            DeviceStatus.Text = "Test mode: fake pianos only (no USB/Bluetooth scan; the demo is silent). Pick one and press Connect.";
            RefreshButton.IsEnabled = true;
            return;
        }
        DeviceStatus.Text = "Looking for USB and Bluetooth MIDI devices…";
        try
        {
            var usb = MidiInputService.FindUsbAsync();
            var ble = MidiInputService.ScanBluetoothAsync(TimeSpan.FromSeconds(5));
            var found = new List<MidiDeviceEntry>(await usb);
            try { found.AddRange(await ble); }
            catch (Exception ex) when (ex is InvalidOperationException or UnauthorizedAccessException or System.Runtime.InteropServices.COMException)
            {
                DeviceStatus.Text = "Bluetooth scan failed: " + ex.Message;
            }
            DeviceBox.ItemsSource = found;
            if (found.Count == 0)
            {
                DeviceStatus.Text = "No MIDI devices found. Check the cable or turn on Bluetooth on the piano.";
            }
            else if (_input.Connected is null)
            {
                DeviceStatus.Text = $"{found.Count} device(s) found. Pick one and press Connect.";
            }
        }
        finally
        {
            RefreshButton.IsEnabled = true;
        }
    }

    private async void OnConnect(object sender, RoutedEventArgs e)
    {
        if (DeviceBox.SelectedItem is not MidiDeviceEntry device)
        {
            DeviceStatus.Text = "Pick a device first.";
            return;
        }
        ConnectButton.IsEnabled = false;
        DeviceStatus.Text = $"Connecting to {device}…";
        try
        {
            if (!await _input.ConnectAsync(device))
            {
                return; // replaced by a later connect, a disconnect or closing the window
            }
            DeviceStatus.Text = $"Connected: {device}";
            _receivedNotes = 0;
            MidiActivity.Text = "Waiting for notes… play a key on the piano.";
            DisconnectButton.IsEnabled = true;
            Notice.IsOpen = false;
        }
        catch (Exception ex) when (ex is InvalidOperationException or UnauthorizedAccessException or System.Runtime.InteropServices.COMException)
        {
            DeviceStatus.Text = "Could not connect: " + ex.Message;
        }
        finally
        {
            ConnectButton.IsEnabled = true;
        }
    }

    private void OnDisconnect(object sender, RoutedEventArgs e)
    {
        _input.Disconnect();
        DisconnectButton.IsEnabled = false;
        MidiActivity.Text = "";
        DeviceStatus.Text = "Not connected. The on-screen keyboard works without a device.";
    }

    private void OnDeviceLost(MidiDeviceEntry device)
    {
        DisconnectButton.IsEnabled = false;
        MidiActivity.Text = "";
        DeviceStatus.Text = $"Lost connection to {device}.";
        Show(InfoBarSeverity.Warning, "Piano disconnected",
            $"{device} is no longer connected. Pick a device and press Connect to continue. The on-screen keyboard still works.");
    }

    private void Show(InfoBarSeverity severity, string title, string message)
    {
        Notice.Severity = severity;
        Notice.Title = title;
        Notice.Message = message;
        Notice.IsOpen = true;
    }

    // ---- About ----

    private async void OnAbout(object sender, RoutedEventArgs e)
    {
        var verovioDir = Path.Combine(AppContext.BaseDirectory, "verovio");
        static string? ReadOrNull(string path)
        {
            try
            {
                return File.ReadAllText(path).Trim();
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                return null;
            }
        }

        var (verovioSource, verovioNotices) = await Task.Run(() => (
            ReadOrNull(Path.Combine(verovioDir, "verovio-source.txt")),
            ReadOrNull(Path.Combine(verovioDir, ThirdPartyNotices.VerovioNoticesFile))));

        var panel = new StackPanel { Spacing = 4, MaxWidth = 560 };
        var version = typeof(MainWindow).Assembly.GetName().Version;
        panel.Children.Add(new TextBlock
        {
            Text = $"Piano Coach for Windows {version?.ToString(3)}. It uses these components:",
            TextWrapping = TextWrapping.Wrap,
        });
        foreach (var c in ThirdPartyNotices.Components)
        {
            panel.Children.Add(new TextBlock
            {
                Text = $"{c.Name} {c.Version}".TrimEnd() + " · " + c.License,
                Style = (Style)Application.Current.Resources["BodyStrongTextBlockStyle"],
                TextWrapping = TextWrapping.Wrap,
                Margin = new Thickness(0, 12, 0, 0),
            });
            panel.Children.Add(new TextBlock { Text = c.Use, TextWrapping = TextWrapping.Wrap });
            var links = new StackPanel { Orientation = Orientation.Horizontal };
            links.Children.Add(new HyperlinkButton { Content = "Source", NavigateUri = new Uri(c.SourceUrl) });
            if (c.LicenseUrl is not null)
            {
                links.Children.Add(new HyperlinkButton { Content = "License", NavigateUri = new Uri(c.LicenseUrl) });
            }

            if (c.Name == "Verovio")
            {
                var open = new HyperlinkButton { Content = "License files in this app" };
                open.Click += (_, _) => Process.Start(new ProcessStartInfo("explorer.exe", $"\"{verovioDir}\"") { UseShellExecute = true });
                links.Children.Add(open);
            }
            panel.Children.Add(links);

            if (c.Name == "Verovio")
            {
                panel.Children.Add(new TextBlock
                {
                    Text = verovioSource is null
                        ? "The Verovio source note (verovio-source.txt) is missing from this copy of the app."
                        : "This copy: " + verovioSource,
                    TextWrapping = TextWrapping.Wrap,
                    IsTextSelectionEnabled = true,
                    Foreground = (Microsoft.UI.Xaml.Media.Brush)Application.Current.Resources["TextFillColorSecondaryBrush"],
                });

                var notices = new Expander
                {
                    Header = "Notices of the components inside Verovio",
                    HorizontalAlignment = HorizontalAlignment.Stretch,
                    HorizontalContentAlignment = HorizontalAlignment.Stretch,
                    Margin = new Thickness(0, 4, 0, 0),
                    Content = new TextBlock
                    {
                        Text = verovioNotices
                            ?? $"The notices file ({ThirdPartyNotices.VerovioNoticesFile}) is missing from this copy of the app.",
                        TextWrapping = TextWrapping.Wrap,
                        IsTextSelectionEnabled = true,
                        FontFamily = new Microsoft.UI.Xaml.Media.FontFamily("Cascadia Mono, Consolas"),
                        FontSize = 11,
                    },
                };
                Microsoft.UI.Xaml.Automation.AutomationProperties.SetAutomationId(notices, "VerovioNotices");
                panel.Children.Add(notices);
            }
        }

        await new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            Title = "About and open-source licenses",
            Content = new ScrollViewer { Content = panel, MaxHeight = 480 },
            CloseButtonText = "Close",
            DefaultButton = ContentDialogButton.Close,
        }.ShowAsync();
    }
}
