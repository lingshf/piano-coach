using System.Diagnostics;
using System.Globalization;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using PianoCoach.Practice;
using PianoCoach.Score;
using Windows.Storage;
using Windows.Storage.Pickers;

namespace PianoCoach.App;

/// <summary>
/// Import from image/PDF: tools/omr/omr.py runs Audiveris (installed separately, AGPL, never bundled) and the result is
/// proof-read, added to the library or saved. Imported scores can be fixed in MuseScore or Audiveris; the score
/// reloads, at the same place, when the file changes.
/// </summary>
public sealed partial class MainWindow
{
    private const string ProofReadTitle = "Check the score against the original";
    private const string ProofReadText =
        "Recognition from an image (OMR) makes mistakes: wrong pitches or rhythms, missed accidentals, ties, voices or repeats. " +
        "Proof-read it before practising. Fix mistakes from the arrow of Import…: Edit in MuseScore, or Fix recognition in Audiveris.";

    private static readonly string[] OmrTypes = [".png", ".jpg", ".jpeg", ".tif", ".tiff", ".pdf"];

    private ScoreFileWatch? _scoreWatch;
    private ScoreFileWatch? _exportWatch;

    private static string OmrScript => Path.Combine(AppContext.BaseDirectory, "omr", "omr.py");

    /// <summary>%LOCALAPPDATA%\PianoCoach\Omr: one folder per recognition, with the Audiveris project used to fix it.</summary>
    private static string OmrWorkDir => Path.Combine(Path.GetDirectoryName(Path.TrimEndingDirectorySeparator(ImportedScoresDir))!, "Omr");

    private ScoreEntry? SelectedImported => _selection.CurrentKey as ScoreEntry is { Imported: true } e ? e : null;

    private async void OnOmrImport(object sender, RoutedEventArgs e)
    {
        if (_loader is not { } loader)
        {
            return;
        }

        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.PicturesLibrary };
        foreach (var type in OmrTypes)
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
        string? work = null;
        try
        {
            var stem = Path.GetFileNameWithoutExtension(file.Name);
            work = Path.Combine(OmrWorkDir, $"{ScoreImport.StoredName(stem, [])[..^(ScoreImport.Extension.Length + 1)]}-{DateTime.Now:yyyyMMdd-HHmmss}");
            var result = await RecogniseAsync(file.Path, work);
            if (result is null)
            {
                return; // cancelled
            }

            if (!result.Ok)
            {
                await ShowOmrFailureAsync(file.Name, result);
                return;
            }

            var (scores, problems) = await ReadOutputsAsync(loader, result);
            if (scores.Count == 0)
            {
                await ShowOmrFailureAsync(file.Name, result with { Ok = false, Code = "no-output", Message = "Audiveris produced no score with notes to practise.", Errors = [.. result.Errors, .. problems] });
                return;
            }

            if (await ReviewAsync(file, result, scores, [.. result.Errors, .. problems]) is { } added)
            {
                work = null; // kept: the Audiveris project is needed to fix the recognition later
                ScoreBox.SelectedItem = added;
            }
        }
        finally
        {
            if (work is not null)
            {
                TryDeleteDirectory(work);
            }

            ImportButton.IsEnabled = true;
        }
    }

    /// <summary>Runs the wrapper behind a progress dialog; null if the user cancelled.</summary>
    private async Task<OmrResult?> RecogniseAsync(string source, string work)
    {
        var status = new TextBlock { Text = "Starting Audiveris…", TextWrapping = TextWrapping.Wrap };
        var bar = new ProgressBar { Minimum = 0, Maximum = 1, IsIndeterminate = true };
        var dialog = new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            RequestedTheme = Root.RequestedTheme,
            Title = $"Reading \"{Path.GetFileName(source)}\"",
            Content = new StackPanel
            {
                Spacing = 12,
                MinWidth = 420,
                Children =
                {
                    status,
                    bar,
                    new TextBlock { Text = "Audiveris takes about 40 seconds per page.", Opacity = 0.7, TextWrapping = TextWrapping.Wrap },
                },
            },
            CloseButtonText = "Cancel",
        };
        using var cancel = new CancellationTokenSource();
        var progress = new Progress<OmrProgress>(p =>
        {
            bar.IsIndeterminate = p.Fraction <= 0;
            bar.Value = p.Fraction;
            var page = p.Sheets > 1 ? $"page {p.Sheet} of {p.Sheets}, " : "";
            status.Text = $"Recognising: {page}{StepName(p.Step)} ({p.Fraction:P0})";
        });
        var run = OmrRunner.RunAsync(OmrScript, source, work, progress, cancel: cancel.Token);
        var shown = dialog.ShowAsync().AsTask();
        var first = await Task.WhenAny(run, shown);
        if (first == shown)
        {
            await cancel.CancelAsync();
            await run;
            return null;
        }

        dialog.Hide();
        await shown;
        return await run;
    }

    private static string StepName(string step) => step switch
    {
        "START" or "LOAD" => "loading",
        "BINARY" or "SCALE" or "GRID" => "finding staves",
        "HEADERS" => "reading clefs and keys",
        "STEM_SEEDS" or "BEAMS" or "LEDGERS" or "HEADS" or "STEMS" or "REDUCTION" or "CUE_BEAMS" => "finding notes",
        "TEXTS" => "reading text",
        "MEASURES" or "CHORDS" or "CURVES" or "SYMBOLS" or "LINKS" => "reading measures and symbols",
        "RHYTHMS" => "checking rhythms",
        "PAGE" => "finishing the page",
        "EXPORT" => "writing MusicXML",
        _ => step.ToLowerInvariant(),
    };

    /// <summary>Each movement Audiveris wrote, checked like any import (MusicXML that Verovio reads, with notes).</summary>
    private static async Task<(List<(OmrOutput Output, string Text)> Scores, List<string> Problems)> ReadOutputsAsync(ScoreLoader loader, OmrResult result)
    {
        var scores = new List<(OmrOutput, string)>();
        var problems = new List<string>();
        foreach (var output in result.Outputs)
        {
            var label = output.Movement > 0 ? $"Movement {output.Movement}" : "The score";
            try
            {
                var text = await Task.Run(() => ScoreImport.MusicXml(File.ReadAllBytes(output.Path)));
                var doc = await loader.LoadAsync(text);
                if (doc.Timeline.ExpectedEvents(Hands.Both).Any())
                {
                    scores.Add((output, text));
                }
                else
                {
                    problems.Add($"{label} has no notes to practise.");
                }
            }
            catch (Exception ex) when (ex is ScoreImportException or FormatException or IOException or UnauthorizedAccessException)
            {
                problems.Add($"{label} could not be read: {ex.Message}");
            }
        }

        return (scores, problems);
    }

    private async Task ShowOmrFailureAsync(string name, OmrResult result)
    {
        var title = result.Code switch
        {
            "audiveris-missing" => "Install Audiveris to read images",
            OmrResult.PythonMissing => "Install Python to read images",
            _ => $"Could not read \"{name}\"",
        };
        var panel = new StackPanel { Spacing = 8, MaxWidth = 520 };
        panel.Children.Add(new TextBlock { Text = result.Message, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        foreach (var error in result.Errors.Where(er => !result.Message.Contains(er, StringComparison.Ordinal)).Take(8))
        {
            panel.Children.Add(new TextBlock { Text = "• " + error, TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true });
        }

        if (result.Code is "failed" or "no-output")
        {
            panel.Children.Add(new TextBlock
            {
                Text = "Audiveris reads printed sheet music (not handwriting). Use a sharp, straight scan or PDF at 300 dpi, under 20 megapixels per page.",
                TextWrapping = TextWrapping.Wrap,
                Opacity = 0.8,
            });
        }

        if (result.Log is { } log)
        {
            panel.Children.Add(new TextBlock { Text = $"Audiveris log: {log}", TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true, Opacity = 0.7 });
        }

        await new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            RequestedTheme = Root.RequestedTheme,
            Title = title,
            Content = new ScrollViewer { Content = panel, MaxHeight = 420 },
            CloseButtonText = "OK",
        }.ShowAsync();
    }

    /// <summary>Proof-read notice, problems, library details; "Add to my scores" stores every movement. Returns the first entry added, or null.</summary>
    private async Task<ScoreEntry?> ReviewAsync(StorageFile original, OmrResult result, List<(OmrOutput Output, string Text)> scores, List<string> problems)
    {
        var stem = Path.GetFileNameWithoutExtension(original.Name);
        var panel = new StackPanel { Spacing = 10, Width = 520 };
        panel.Children.Add(new InfoBar { IsOpen = true, IsClosable = false, Severity = InfoBarSeverity.Warning, Title = ProofReadTitle, Message = ProofReadText });
        var pages = result.Sheets > 0 ? $"{result.Sheets} page(s)" : "the file";
        var movements = scores.Count == 1 ? "one score" : $"{scores.Count} scores (one per movement)";
        panel.Children.Add(new TextBlock { Text = $"Audiveris read {pages} into {movements}.", TextWrapping = TextWrapping.Wrap });
        if (problems.Count > 0)
        {
            panel.Children.Add(new InfoBar
            {
                IsOpen = true,
                IsClosable = false,
                Severity = InfoBarSeverity.Error,
                Title = "Some of it could not be read",
                Message = string.Join("\n", problems.Take(6)),
            });
        }

        if (result.Warnings.Count > 0)
        {
            panel.Children.Add(new InfoBar { IsOpen = true, IsClosable = false, Severity = InfoBarSeverity.Informational, Message = string.Join("\n", result.Warnings.Take(4)) });
        }

        var form = new ImportForm(stem, ScoreFacts.Read(scores[0].Text).Composer);
        form.AddTo(panel);

        var saveAs = new Button { Content = "Save MusicXML as…" };
        saveAs.Click += async (_, _) =>
        {
            foreach (var (output, text) in scores)
            {
                var name = output.Movement > 0 ? $"{stem} {output.Movement}" : stem;
                if (!await SaveMusicXmlAsAsync(name, text))
                {
                    break;
                }
            }
        };
        var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { saveAs } };
        if (result.Book is { } book)
        {
            var fix = new Button { Content = "Open in Audiveris…" };
            ToolTipService.SetToolTip(fix, "Fix the recognition in the Audiveris editor first. After you add the score, Piano Coach re-imports it whenever you export from Audiveris again.");
            fix.Click += (_, _) => LaunchAudiveris(book, result.Audiveris);
            row.Children.Add(fix);
        }

        panel.Children.Add(row);
        var dialog = new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            RequestedTheme = Root.RequestedTheme,
            Title = "Recognised score",
            Content = new ScrollViewer { Content = panel, MaxHeight = 560 },
            PrimaryButtonText = "Add to my scores",
            CloseButtonText = "Discard",
            DefaultButton = ContentDialogButton.Primary,
        };
        if (await dialog.ShowAsync() != ContentDialogResult.Primary)
        {
            return null;
        }

        var given = form.Meta("omr");
        var title = given.Title;
        ScoreEntry? first = null;
        try
        {
            foreach (var (output, text) in scores)
            {
                var suffix = scores.Count > 1 && output.Movement > 0 ? $" {output.Movement}" : "";
                var baseName = (title.En.Length > 0 ? title.En : title.Zh.Length > 0 ? title.Zh : stem) + suffix;
                var meta = given with
                {
                    Title = scores.Count > 1 && output.Movement > 0
                        ? new BilingualTitle(title.Zh.Length > 0 ? $"{title.Zh} {output.Movement}" : "", title.En.Length > 0 ? $"{title.En} {output.Movement}" : "")
                        : title,
                    Original = original.Path,
                    Book = result.Book,
                    Export = output.Path,
                };
                var (path, facts) = await Task.Run(() =>
                {
                    var stored = ScoreImport.Store(ImportedScoresDir, baseName + "." + ScoreImport.Extension, text);
                    meta.Save(stored);
                    return (stored, ScoreFacts.Read(text));
                });
                var entry = ScoreEntry.Import(path, meta, facts);
                AddImported(entry);
                first ??= entry;
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Error, "Could not add the score", ex.Message);
        }

        if (first is not null)
        {
            Show(InfoBarSeverity.Warning, ProofReadTitle, ProofReadText);
        }

        return first;
    }

    private async Task<bool> SaveMusicXmlAsAsync(string name, string text)
    {
        var picker = new FileSavePicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary, SuggestedFileName = name };
        picker.FileTypeChoices.Add("MusicXML", [".musicxml"]);
        WinRT.Interop.InitializeWithWindow.Initialize(picker, WinRT.Interop.WindowNative.GetWindowHandle(this));
        var target = await picker.PickSaveFileAsync();
        if (target is null)
        {
            return false;
        }

        try
        {
            await FileIO.WriteTextAsync(target, text, Windows.Storage.Streams.UnicodeEncoding.Utf8);
            Show(InfoBarSeverity.Success, "Saved", target.Path);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Error, $"Could not save \"{target.Name}\"", ex.Message);
            return false;
        }
    }

    private async void OnSaveScoreAs(object sender, RoutedEventArgs e)
    {
        if (SelectedImported is not { } entry)
        {
            return;
        }

        try
        {
            var text = await Task.Run(() => File.ReadAllText(entry.Path));
            await SaveMusicXmlAsAsync(Path.GetFileNameWithoutExtension(entry.Path), text);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Error, $"Could not read \"{entry.Title}\"", ex.Message);
        }
    }

    private void OnEditInMuseScore(object sender, RoutedEventArgs e)
    {
        if (SelectedImported is not { } entry)
        {
            return;
        }

        if (ExternalEditors.FindMuseScore() is not { } museScore)
        {
            Show(InfoBarSeverity.Warning, "MuseScore is not installed", ExternalEditors.MuseScoreHint);
            return;
        }

        if (Launch(museScore, entry.Path))
        {
            Show(InfoBarSeverity.Informational, "Editing in MuseScore",
                $"When you are done, use File ▸ Export ▸ MusicXML (uncompressed .musicxml) and replace {entry.Path}. Piano Coach reloads it and keeps your place.");
        }
    }

    private void OnFixInAudiveris(object sender, RoutedEventArgs e)
    {
        if (SelectedImported is not { } entry)
        {
            return;
        }

        var meta = ScoreMeta.Load(entry.Path);
        if (meta?.Book is not { } book || !File.Exists(book))
        {
            Show(InfoBarSeverity.Warning, "No Audiveris project for this score",
                "Only scores imported from an image or PDF (with From image/PDF…) can be fixed in Audiveris. Use Edit in MuseScore instead.");
            return;
        }

        LaunchAudiveris(book, null);
    }

    private void LaunchAudiveris(string book, string? known)
    {
        if (ExternalEditors.FindAudiveris(known) is not { } audiveris)
        {
            Show(InfoBarSeverity.Warning, "Audiveris is not installed", ExternalEditors.AudiverisHint);
            return;
        }

        if (Launch(audiveris, book))
        {
            Show(InfoBarSeverity.Informational, "Fixing in Audiveris",
                "Correct the wrong symbols, then Book ▸ Export book to write the MusicXML again (same folder and name) and Book ▸ Save book. Piano Coach re-imports it and keeps your place.");
        }
    }

    private bool Launch(string program, string file)
    {
        try
        {
            var start = new ProcessStartInfo(program) { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(file)! };
            start.ArgumentList.Add(file);
            using var _ = Process.Start(start);
            return true;
        }
        catch (Exception ex) when (ex is System.ComponentModel.Win32Exception or InvalidOperationException or IOException)
        {
            Show(InfoBarSeverity.Error, $"Could not start {Path.GetFileNameWithoutExtension(program)}", ex.Message);
            return false;
        }
    }

    // ---- Reload after an outside edit ----

    /// <summary>Watches the selected imported score (reload) and, if it was recognised, the MusicXML Audiveris exports (re-import).</summary>
    private void WatchSelected()
    {
        StopWatching();
        if (SelectedImported is not { } entry)
        {
            return;
        }

        try
        {
            _scoreWatch = new ScoreFileWatch(entry.Path, TimeSpan.FromMilliseconds(600));
            _scoreWatch.Changed += (watch, content) => DispatcherQueue.TryEnqueue(() => _ = ReloadAsync(entry, content));
            if (ScoreMeta.Load(entry.Path)?.Export is { } export && Directory.Exists(Path.GetDirectoryName(export)))
            {
                _exportWatch = new ScoreFileWatch(export, TimeSpan.FromSeconds(1));
                _exportWatch.Changed += (_, content) => Reimport(entry, content);
            }
        }
        catch (Exception ex) when (ex is ArgumentException or IOException or UnauthorizedAccessException)
        {
            Show(InfoBarSeverity.Warning, "Changes made in other programs will not reload automatically", ex.Message);
        }
    }

    private void StopWatching()
    {
        _scoreWatch?.Dispose();
        _exportWatch?.Dispose();
        _scoreWatch = _exportWatch = null;
    }

    /// <summary>Audiveris exported again after a fix: the stored score is replaced, which reloads it.</summary>
    private void Reimport(ScoreEntry entry, byte[] content)
    {
        try
        {
            ScoreImport.Overwrite(entry.Path, ScoreImport.MusicXml(content));
        }
        catch (Exception ex) when (ex is ScoreImportException or IOException or UnauthorizedAccessException)
        {
            DispatcherQueue.TryEnqueue(() => Show(InfoBarSeverity.Warning, "Could not re-import from Audiveris", ex.Message));
        }
    }

    private async Task ReloadAsync(ScoreEntry entry, byte[] content)
    {
        if (_loader is not { } loader || _closed || _selection.Loading || !Equals(_selection.CurrentKey, entry))
        {
            return;
        }

        if (_quickFix is { } quick)
        {
            string? text = null;
            try
            {
                text = await Task.Run(() => ScoreImport.MusicXml(content));
            }
            catch (ScoreImportException)
            {
            }

            if (text == _quickFixOnDisk)
            {
                return; // a late or repeated change notice for the version quick fix is editing
            }

            if (quick.Dirty)
            {
                Show(InfoBarSeverity.Warning, $"\"{entry.Title}\" changed in another program", "Your unsaved quick fixes are kept; saving them replaces that change.");
                return;
            }

            StopQuickFix(); // nothing unsaved: show the other program's version
        }

        var place = new PracticePlace(SectionCheck.IsChecked == true, (int)FromBox.Value, (int)ToBox.Value, (int)FromPassBox.Value, Score.ScrollOffset, Score.Following);
        ScoreDocument doc;
        try
        {
            var text = await Task.Run(() => ScoreImport.MusicXml(content));
            doc = await loader.LoadAsync(text, Score.WantedPageWidth);
            if (!doc.Timeline.ExpectedEvents(Hands.Both).Any())
            {
                throw new FormatException("The score has no notes to practise.");
            }
        }
        catch (Exception ex) when (ex is ScoreImportException or FormatException or ObjectDisposedException)
        {
            Show(InfoBarSeverity.Warning, $"\"{entry.Title}\" changed but could not be read", $"{ex.Message} The previous version stays loaded.");
            return;
        }

        if (_closed || _selection.Loading || !Equals(_selection.CurrentKey, entry))
        {
            return;
        }

        if (_demo.Active)
        {
            _demoStoppedBy = "score reloaded";
            _demo.Stop();
        }

        CommitScore(doc, place);
        Show(InfoBarSeverity.Success, $"Reloaded \"{entry.Title}\"", "The score changed on disk. Your section and place are kept.");
    }

    private static void TryDeleteDirectory(string dir)
    {
        try
        {
            if (Directory.Exists(dir))
            {
                Directory.Delete(dir, true);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // A leftover recognition folder is harmless.
        }
    }

    /// <summary>What the file says, above the import form: "4/4 · C major · 16 measures · 1:04 at 60 BPM".</summary>
    private static string ImportFactsText(ScoreFacts facts)
    {
        var parts = new List<string> { facts.Metre };
        if (facts.Key.Length > 0)
        {
            parts.Add(facts.Key);
        }

        if (facts.Measures > 0)
        {
            parts.Add(string.Create(CultureInfo.InvariantCulture, $"{facts.Measures} measures"));
            parts.Add(string.Create(CultureInfo.InvariantCulture, $"{facts.DurationSeconds / 60}:{facts.DurationSeconds % 60:00} at {facts.Tempo:0.#} BPM"));
        }

        return string.Join(" · ", parts);
    }

    /// <summary>
    /// The library details asked for on import (docs/ux.md): both titles, composer, level and tags. A prefilled title or
    /// composer goes in the Chinese box if it has Chinese characters, else the English one; "小星星 / Twinkle" fills both.
    /// </summary>
    private sealed class ImportForm
    {
        private readonly TextBox _zh = new() { Header = "中文标题 · Chinese title", PlaceholderText = "小星星" };
        private readonly TextBox _en = new() { Header = "English title" };
        private readonly TextBox _composerZh = new() { Header = "作曲 · Composer (Chinese)" };
        private readonly TextBox _composerEn = new() { Header = "Composer", PlaceholderText = "Traditional" };
        private readonly ComboBox _level = new() { Header = "Level", MinWidth = 160 };
        private readonly TextBox _tags = new() { Header = "Tags", PlaceholderText = "folk, hands-together", MinWidth = 340 };

        public ImportForm(string title, string composer)
        {
            Fill(_zh, _en, title);
            Fill(_composerZh, _composerEn, composer);
            _level.Items.Add("未分级 · Unrated");
            for (var l = 1; l <= 6; l++)
            {
                _level.Items.Add(string.Create(CultureInfo.InvariantCulture, $"{l}"));
            }

            _level.SelectedIndex = 0;
            AutomationProperties.SetAutomationId(_zh, "OmrTitleZh");
            AutomationProperties.SetAutomationId(_en, "OmrTitleEn");
            AutomationProperties.SetAutomationId(_composerZh, "OmrComposerZh");
            AutomationProperties.SetAutomationId(_composerEn, "OmrComposerEn");
            AutomationProperties.SetAutomationId(_level, "OmrLevel");
            AutomationProperties.SetAutomationId(_tags, "OmrTags");
        }

        public void AddTo(Panel panel)
        {
            panel.Children.Add(_zh);
            panel.Children.Add(_en);
            panel.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12, Children = { _composerEn, _composerZh } });
            panel.Children.Add(new StackPanel { Orientation = Orientation.Horizontal, Spacing = 12, Children = { _level, _tags } });
            _composerEn.MinWidth = _composerZh.MinWidth = 250;
        }

        public ScoreMeta Meta(string origin) => new()
        {
            Title = new BilingualTitle(_zh.Text.Trim(), _en.Text.Trim()),
            Composer = new BilingualTitle(_composerZh.Text.Trim(), _composerEn.Text.Trim()),
            Level = _level.SelectedIndex > 0 ? _level.SelectedIndex : null,
            Tags = ScoreMeta.ParseTags(_tags.Text),
            Origin = origin,
        };

        private static void Fill(TextBox zh, TextBox en, string text)
        {
            var halves = text.Split('/', 2, StringSplitOptions.TrimEntries);
            if (halves.Length == 2 && HasChinese(halves[0]) && !HasChinese(halves[1]))
            {
                (zh.Text, en.Text) = (halves[0], halves[1]);
            }
            else
            {
                (HasChinese(text) ? zh : en).Text = text;
            }
        }

        private static bool HasChinese(string text) => text.Any(c => c is >= '\u4e00' and <= '\u9fff' or >= '\u3400' and <= '\u4dbf');
    }
}
