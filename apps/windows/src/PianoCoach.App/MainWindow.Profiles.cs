using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using PianoCoach.Practice;

namespace PianoCoach.App;

/// <summary>
/// W16: local profiles (each with its own history, stars, streak and daily goal), kid and adult modes and the parent area.
/// A kid profile practises in wait mode with a goal of one clean pass, sees kind feedback and a star result, and reaches
/// profiles, piano setup and importing only through the parent check. The MIDI connection belongs to the app and stays
/// connected when the profile changes.
/// </summary>
public sealed partial class MainWindow
{
    private readonly ProfileStore _profiles = new(HistoryDir);
    private readonly ParentGate _parent = new();
    private readonly Dictionary<string, HistoryStore> _stores = [];
    private IReadOnlyList<Profile> _profileList = [];
    private Profile? _profile;
    private IReadOnlyList<HistoryEntry> _entries = [];
    private bool _parentTools;
    private bool _fromPassNeeded;

    private bool Kid => _profile?.Mode == ProfileMode.Kid;

    private HistoryStore Store(Profile p)
    {
        if (!_stores.TryGetValue(p.Id, out var store))
        {
            store = new HistoryStore(_profiles.HistoryPath(p));
            _stores[p.Id] = store;
        }

        return store;
    }

    private HistoryStore? CurrentStore => _profile is { } p ? Store(p) : null;

    /// <summary>The name of the profile whose history <paramref name="store"/> is ("Another profile" if it was deleted).</summary>
    private string OwnerOf(HistoryStore store) =>
        _profileList.FirstOrDefault(p => _stores.TryGetValue(p.Id, out var s) && s == store)?.Name ?? "Another profile";

    private void DisposeProfiles()
    {
        foreach (var store in _stores.Values)
        {
            store.Dispose();
        }

        _profiles.Dispose();
    }

    private async Task StartProfilesAsync()
    {
        try
        {
            var state = await _profiles.LoadAsync();
            if (_closed)
            {
                return;
            }

            _profileList = state.Profiles;
            if (state.SetAsideAs is { } aside)
            {
                Show(InfoBarSeverity.Warning, "The profiles list could not be read", $"It was kept as {aside} in {HistoryDir}; the profiles of the saved histories were restored.");
            }
            else if (state.Migrated)
            {
                Show(InfoBarSeverity.Informational, "Profiles are here",
                    $"Your practice history from before is now in the profile \"{Profiles.DefaultName}\". Add one for each player in 🔒 Parent.");
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            if (_closed)
            {
                return;
            }

            Show(InfoBarSeverity.Error, "Could not read the profiles", ex.Message);
            HistoryStatus.Text = "The history could not be read.";
            return;
        }

        if (_profileList.Count > 1)
        {
            ShowPicker(cancellable: false);
        }
        else
        {
            UseProfile(_profileList[0]);
        }
    }

    /// <summary>Switches to <paramref name="p"/>: its history, its mode's layout and a fresh practice of the current score.</summary>
    private void UseProfile(Profile p)
    {
        if (_demo.Active)
        {
            _demoStoppedBy = "profile switch";
            _demo.Stop();
        }

        var switched = _profile?.Id != p.Id;
        _profile = p;
        PickerPanel.Visibility = Visibility.Collapsed;
        ResultPanel.Visibility = Visibility.Collapsed;
        ProfileButton.Content = $"{p.Avatar} {p.Name}";
        AutomationProperties.SetName(ProfileButton, $"Profile: {p.Name}");
        if (switched)
        {
            _parentTools = false;
            _entries = [];
            _historyLoaded = false;
            HistoryList.ItemsSource = null;
            HistoryStatus.Text = "Loading…";
            if (p.Mode == ProfileMode.Kid)
            {
                _parent.Close();
            }
        }

        if (switched)
        {
            ApplyProfileZoom(p);
        }

        ApplyLayout();
        if (!_selection.Loading)
        {
            NewSession();
        }

        KidHome.Visibility = Kid ? Visibility.Visible : Visibility.Collapsed;
        RefreshKidHome();
        if (switched)
        {
            _ = LoadHistoryAsync();
        }
    }

    private void ApplyLayout()
    {
        var kid = Kid;
        var adult = kid ? Visibility.Collapsed : Visibility.Visible;
        var adultOrParent = kid && !_parentTools ? Visibility.Collapsed : Visibility.Visible;
        foreach (var e in new UIElement[] { ScoreBox, HandsBox, SectionCheck, FromBox, ToBox, PauseButton, SpeedBox, DemoSeparator, PracticeHeading, ModePanel, StartPanel, ReportPanel, TempoInfo })
        {
            e.Visibility = adult;
        }

        ImportButton.Visibility = DeleteScoreButton.Visibility = DevicePanel.Visibility = adultOrParent;
        LibraryButton.Visibility = kid ? Visibility.Collapsed : Visibility.Visible; // a kid picks from the shelves
        FromPassBox.Visibility = !kid && _fromPassNeeded ? Visibility.Visible : Visibility.Collapsed;
        GoalBox.Visibility = !kid && !TempoMode ? Visibility.Visible : Visibility.Collapsed;
        HomeButton.Visibility = KidRow.Visibility = kid ? Visibility.Visible : Visibility.Collapsed;
        var kidButton = kid ? (Style)Application.Current.Resources["PcKidButton"] : null;
        foreach (var b in new[] { RestartButton, DemoButton, ProfileButton, ParentButton, ZoomOutButton, ZoomResetButton, ZoomInButton })
        {
            b.Style = kidButton;
        }
        LastResultText.FontSize = kid ? 28 : 14;
        ProgressText.FontSize = kid ? 20 : 14;
        if (!kid)
        {
            LastResultText.ClearValue(TextBlock.ForegroundProperty);
        }

        SyncKidToggles();
    }

    private void SyncKidToggles()
    {
        KidBoth.IsChecked = HandsBox.SelectedIndex is not (1 or 2);
        KidRight.IsChecked = HandsBox.SelectedIndex == 1;
        KidLeft.IsChecked = HandsBox.SelectedIndex == 2;
        KidSlow.IsChecked = SpeedBox.SelectedIndex == 0;
        KidMedium.IsChecked = SpeedBox.SelectedIndex == 1;
        KidFast.IsChecked = SpeedBox.SelectedIndex is not (0 or 1);
    }

    private void OnKidHands(object sender, RoutedEventArgs e)
    {
        HandsBox.SelectedIndex = ReferenceEquals(sender, KidRight) ? 1 : ReferenceEquals(sender, KidLeft) ? 2 : 0;
        SyncKidToggles();
    }

    private void OnKidSpeed(object sender, RoutedEventArgs e)
    {
        SpeedBox.SelectedIndex = ReferenceEquals(sender, KidSlow) ? 0 : ReferenceEquals(sender, KidMedium) ? 1 : 2;
        SyncKidToggles();
    }

    // ---- Kid home ----

    private void OnHome(object sender, RoutedEventArgs e)
    {
        if (_demo.Active)
        {
            _demoStoppedBy = "home";
            _demo.Stop();
        }

        ResultPanel.Visibility = Visibility.Collapsed;
        if (Kid)
        {
            KidHome.Visibility = Visibility.Visible;
            RefreshKidHome();
        }
    }

    private IEnumerable<ScoreEntry> Scores => ScoreBox.Items.OfType<ScoreEntry>();

    private ScoreEntry? ContinueScore =>
        _entries.OrderByDescending(h => h.FinishedAt).Select(h => Scores.FirstOrDefault(s => ScoreIdOf(s) == h.ScoreId)).FirstOrDefault(s => s is not null)
            ?? _selection.CurrentKey as ScoreEntry ?? Scores.FirstOrDefault();

    private void RefreshKidHome()
    {
        if (!Kid || _profile is not { } p)
        {
            return;
        }

        KidGreeting.Text = $"{p.Avatar} 你好，{p.Name}！ · Hi {p.Name}!";
        KidSwitchButton.Visibility = _profileList.Count > 1 ? Visibility.Visible : Visibility.Collapsed;
        if (ContinueScore is { } next)
        {
            var stars = Stars.Text(Stars.Best(_entries, ScoreIdOf(next)));
            var title = !next.Imported && next.Piece.Title.Zh != next.Title ? $"{next.Piece.Title.Zh} · {next.Title}" : next.Title;
            ContinueTitle.Text = $"{title}   {stars}";
            ContinueButton.Tag = next;
            AutomationProperties.SetName(ContinueButton, $"Continue: {title} {stars}");
        }

        FillShelves();

        var today = DateOnly.FromDateTime(DateTime.Now);
        var zone = TimeZoneInfo.Local;
        var week = PracticeDays.Week(_entries, today, zone);
        string[] days = ["一", "二", "三", "四", "五", "六", "日"];
        WeekStickers.Children.Clear();
        for (var i = 0; i < week.Count; i++)
        {
            WeekStickers.Children.Add(new StackPanel
            {
                Spacing = 2,
                Children =
                {
                    new TextBlock { Text = week[i] ? "⭐" : "○", FontSize = 30, HorizontalAlignment = HorizontalAlignment.Center },
                    new TextBlock { Text = days[i], FontSize = 16, HorizontalAlignment = HorizontalAlignment.Center },
                },
            });
        }

        var practised = week.Count(d => d);
        AutomationProperties.SetName(WeekStickers, $"This week: {practised} day{(practised == 1 ? "" : "s")} with practice");
        var streak = PracticeDays.Streak(_entries, today, zone);
        StreakText.Text = streak > 0 ? $"🔥 连续 {streak} 天 · {streak}-day streak" : "🌱 今天开始吧 · Start today";
        var minutes = PracticeDays.PractisedOn(_entries, today, zone).TotalMinutes;
        GoalProgress.Value = Math.Min(1, minutes / p.DailyGoalMinutes);
        GoalText.Text = $"🎯 今天 {Math.Floor(minutes):0} / {p.DailyGoalMinutes} 分钟 · {Math.Floor(minutes):0} of {p.DailyGoalMinutes} min today" +
            (minutes >= p.DailyGoalMinutes ? " ✅" : "");
    }

    private void OnContinue(object sender, RoutedEventArgs e) => Practise(ContinueButton.Tag as ScoreEntry ?? ContinueScore);

    private void OnShelfCard(object sender, RoutedEventArgs e) => Practise((sender as Button)?.Tag as ScoreEntry);

    /// <summary>From the kid home to the practice of <paramref name="score"/>, from its start.</summary>
    private void Practise(ScoreEntry? score)
    {
        if (score is null)
        {
            return;
        }

        KidHome.Visibility = Visibility.Collapsed;
        if (Equals(ScoreBox.SelectedItem, score))
        {
            if (!_selection.Loading)
            {
                NewSession();
            }
        }
        else
        {
            ScoreBox.SelectedItem = score;
        }
    }

    // ---- Stars ----

    /// <summary>The finished practice's stars: a celebration for a kid, a line in the result for an adult.</summary>
    private void ShowStars(HistoryEntry entry)
    {
        var stars = Stars.For(entry);
        var before = Stars.Best(_entries, entry.ScoreId);
        if (!Kid)
        {
            LastResultText.Text += $" {Stars.Text(stars)}";
            return;
        }

        ResultStars.Text = Stars.Text(stars);
        AutomationProperties.SetName(ResultStars, $"{stars} of {Stars.Max} stars");
        ResultTitle.Text = stars switch
        {
            3 => "太棒了！ · Amazing!",
            2 => "真好！ · Great job!",
            1 => "做到了！ · You did it!",
            _ => "弹完啦！ · All the way through!",
        };
        ResultDetail.Text = entry.ScoreTitle + (stars > before && before > 0 ? " · 新纪录！ New best!" : "") +
            (stars < Stars.Max ? " · 再弹一次，星星会更多 · Play again for more stars" : "");
        ResultPanel.Visibility = Visibility.Visible;
        if (new Windows.UI.ViewManagement.UISettings().AnimationsEnabled)
        {
            var grow = new Storyboard();
            foreach (var property in new[] { "ScaleX", "ScaleY" })
            {
                var a = new DoubleAnimation { From = 0.2, To = 1, Duration = TimeSpan.FromMilliseconds(600), EasingFunction = new BackEase { Amplitude = 0.6 } };
                Storyboard.SetTarget(a, StarsScale);
                Storyboard.SetTargetProperty(a, property);
                grow.Children.Add(a);
            }

            grow.Begin();
        }
        else
        {
            StarsScale.ScaleX = StarsScale.ScaleY = 1;
        }
    }

    private void OnResultAgain(object sender, RoutedEventArgs e)
    {
        ResultPanel.Visibility = Visibility.Collapsed;
        OnRestart(sender, e);
    }

    // ---- Picker ----

    private void OnProfileButton(object sender, RoutedEventArgs e) => ShowPicker(cancellable: true);

    private void OnPickerCancel(object sender, RoutedEventArgs e) => PickerPanel.Visibility = Visibility.Collapsed;

    private void ShowPicker(bool cancellable)
    {
        PickerList.Children.Clear();
        foreach (var p in _profileList)
        {
            var button = new Button
            {
                Style = (Style)Application.Current.Resources["PcKidButton"],
                Margin = new Thickness(10),
                HorizontalAlignment = HorizontalAlignment.Stretch,
                VerticalAlignment = VerticalAlignment.Stretch,
                Tag = p,
                Content = new StackPanel
                {
                    Spacing = 4,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    Children =
                    {
                        new TextBlock { Text = p.Avatar, FontSize = 64, HorizontalAlignment = HorizontalAlignment.Center },
                        new TextBlock { Text = p.Name, FontSize = 22, HorizontalAlignment = HorizontalAlignment.Center, TextTrimming = TextTrimming.CharacterEllipsis },
                    },
                },
            };
            AutomationProperties.SetName(button, $"{p.Avatar} {p.Name}");
            AutomationProperties.SetAutomationId(button, "PickProfile");
            button.Click += (_, _) => UseProfile(p);
            PickerList.Children.Add(button);
        }

        PickerCancelButton.Visibility = cancellable && _profile is not null ? Visibility.Visible : Visibility.Collapsed;
        ResultPanel.Visibility = Visibility.Collapsed;
        PickerPanel.Visibility = Visibility.Visible;
    }

    // ---- Parent area ----

    private async void OnParent(object sender, RoutedEventArgs e)
    {
        if (await CheckParentAsync())
        {
            await ShowParentAreaAsync();
        }
    }

    /// <summary>The parent check: a two-digit addition. Open for <see cref="ParentGate.OpenFor"/> once answered.</summary>
    private async Task<bool> CheckParentAsync()
    {
        if (_parent.IsOpen)
        {
            return true;
        }

        _parent.Ask();
        string? hint = null;
        while (true)
        {
            var answer = new TextBox { PlaceholderText = "Answer", InputScope = new InputScope { Names = { new InputScopeName(InputScopeNameValue.Number) } } };
            AutomationProperties.SetAutomationId(answer, "GateAnswer");
            AutomationProperties.SetName(answer, "Answer");
            var question = new TextBlock { Text = _parent.Question, FontSize = 32, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold };
            AutomationProperties.SetAutomationId(question, "GateQuestion");
            var content = new StackPanel { Spacing = 12, Children = { new TextBlock { Text = "For grown-ups: answer to continue.", TextWrapping = TextWrapping.Wrap }, question, answer } };
            if (hint is not null)
            {
                var wrong = new TextBlock { Text = hint, Foreground = (Brush)Application.Current.Resources["PcTryAgainBrush"] };
                AutomationProperties.SetAutomationId(wrong, "GateHint");
                content.Children.Add(wrong);
            }

            var dialog = new ContentDialog
            {
                XamlRoot = Content.XamlRoot,
                RequestedTheme = Root.RequestedTheme,
                Title = "🔒 家长 · Parent check",
                Content = content,
                PrimaryButtonText = "OK",
                CloseButtonText = "Cancel",
                DefaultButton = ContentDialogButton.Primary,
            };
            if (await dialog.ShowAsync() != ContentDialogResult.Primary)
            {
                return false;
            }

            if (_parent.TryAnswer(answer.Text))
            {
                return true;
            }

            hint = "Not quite. Here is a new one.";
        }
    }

    private sealed record ProfileItem(Profile Profile)
    {
        public override string ToString() => $"{Profile.Avatar} {Profile.Name} ({(Profile.Mode == ProfileMode.Kid ? "kid" : "adult")})";
    }

    /// <summary>The parent's view of one profile's practice (W18): totals, today, streak, best stars per song and the latest sessions.</summary>
    private static string ParentProgressText(Profile p, IReadOnlyList<HistoryEntry> entries)
    {
        var s = ProfileProgress.Summarize(entries, DateOnly.FromDateTime(DateTime.Now), TimeZoneInfo.Local);
        if (s.Sessions == 0)
        {
            return $"{p.Avatar} {p.Name} has no finished sessions yet.";
        }

        static string Plural(int n, string what) => $"{n} {what}{(n == 1 ? "" : "s")}";
        var total = s.Total;
        var lines = new List<string>
        {
            $"{p.Avatar} {p.Name}: {Plural(s.Sessions, "session")}, {(int)total.TotalHours}:{total.Minutes:00} h practised · " +
                $"today {Math.Floor(s.Today.TotalMinutes):0} of {p.DailyGoalMinutes} min · {Plural(s.DaysThisWeek, "day")} this week · " +
                $"{s.Streak}-day streak · ★ {s.Stars} in total",
            "",
            "Songs (best stars)",
        };
        lines.AddRange(s.Scores.Select(x => $"  {x.Title}  {Stars.Text(x.BestStars)} · {Plural(x.Sessions, "session")} · last {x.LastPlayed.ToLocalTime():yyyy-MM-dd}"));
        lines.Add("");
        lines.Add($"Latest {Plural(s.Recent.Count, "session")}");
        lines.AddRange(s.Recent.Select(e => $"  {new HistoryRow(e)}"));
        return string.Join("\n", lines);
    }

    private async Task ShowParentAreaAsync()
    {
        var list = new ComboBox { Header = "Profile", HorizontalAlignment = HorizontalAlignment.Stretch };
        var name = new TextBox { Header = "Name", MaxLength = Profiles.MaxNameLength };
        var avatar = new ComboBox { Header = "Picture", ItemsSource = Profiles.Avatars, FontSize = 20 };
        var mode = new ComboBox { Header = "Mode", Items = { "Kid · 儿童", "Adult · 成人" } };
        var add = new Button { Content = "Add as new" };
        var save = new Button { Content = "Save", Style = (Style)Application.Current.Resources["AccentButtonStyle"] };
        var delete = new Button { Content = "Delete…" };
        var status = new TextBlock { TextWrapping = TextWrapping.Wrap };
        var tools = new CheckBox { Content = "Show piano setup and score import in kid mode", IsChecked = _parentTools };
        var lockNow = new Button { Content = "Lock the parent area" };
        var progress = new TextBlock { TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = true };
        var hide = Enumerable.Range(1, 6).Select(l => new CheckBox
        {
            Content = _catalog?.Level(l) is { } name ? $"{l} {name.Name.Zh} · {name.Name.En}" : $"Level {l}",
            Tag = l,
            MinWidth = 0,
        }).ToList();
        var hidePanel = new VariableSizedWrapGrid { Orientation = Orientation.Horizontal, ItemWidth = 200 };
        foreach (var box in hide)
        {
            AutomationProperties.SetAutomationId(box, $"ParentHideLevel{box.Tag}");
            hidePanel.Children.Add(box);
        }

        IEnumerable<int> Hidden() => hide.Where(b => b.IsChecked == true).Select(b => (int)b.Tag);
        foreach (var (element, id) in new (FrameworkElement, string)[]
        {
            (list, "ParentProfiles"), (name, "ParentName"), (avatar, "ParentAvatar"), (mode, "ParentMode"), (add, "ParentAdd"),
            (save, "ParentSave"), (delete, "ParentDelete"), (status, "ParentStatus"), (tools, "ParentTools"), (lockNow, "ParentLock"),
            (progress, "ParentProgress"),
        })
        {
            AutomationProperties.SetAutomationId(element, id);
        }

        AutomationProperties.SetName(name, "Name");
        AutomationProperties.SetName(avatar, "Picture");
        AutomationProperties.SetName(mode, "Mode");
        var confirmDelete = false;
        var progressFor = 0;
        var setAside = new Dictionary<string, string>(); // profile id → where its unreadable history was kept

        async Task ShowProgress(Profile p)
        {
            var asked = ++progressFor;
            progress.Text = $"Reading {p.Name}'s practice…";
            string text;
            try
            {
                var state = await Store(p).LoadAsync();
                if (state.SetAsideAs is { } aside)
                {
                    setAside[p.Id] = aside;
                }

                text = ParentProgressText(p, state.Entries);
                if (setAside.TryGetValue(p.Id, out var kept))
                {
                    text = $"⚠ {p.Name}'s practice history could not be read. It was kept as {kept} in {HistoryDir} and a new history was started.\n\n{text}";
                }
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                text = $"{p.Name}'s practice history could not be read: {ex.Message}";
            }

            if (asked == progressFor && !_closed)
            {
                progress.Text = text;
                AutomationProperties.SetName(progress, text);
            }
        }

        void Fill(string? selectId)
        {
            list.ItemsSource = _profileList.Select(p => new ProfileItem(p)).ToList();
            list.SelectedIndex = Math.Max(0, _profileList.ToList().FindIndex(p => p.Id == (selectId ?? _profile?.Id)));
            add.IsEnabled = _profileList.Count < Profiles.MaxProfiles;
        }

        list.SelectionChanged += (_, _) =>
        {
            confirmDelete = false;
            delete.Content = "Delete…";
            if (list.SelectedItem is ProfileItem { Profile: var p })
            {
                name.Text = p.Name;
                avatar.SelectedItem = p.Avatar;
                mode.SelectedIndex = p.Mode == ProfileMode.Kid ? 0 : 1;
                foreach (var box in hide)
                {
                    box.IsChecked = p.Hidden.Contains((int)box.Tag);
                }

                delete.IsEnabled = _profileList.Count > 1;
                _ = ShowProgress(p);
            }
        };

        async Task Run(Func<Task<ProfileState>> change, string done, Func<ProfileState, string?> select)
        {
            try
            {
                var state = await change();
                _profileList = state.Profiles;
                Fill(select(state));
                status.Text = done;
                if (_profile is { } current && _profileList.FirstOrDefault(p => p.Id == current.Id) is { } updated && updated != current)
                {
                    if (updated with { HiddenLevels = current.HiddenLevels } == current)
                    {
                        // Only the kid shelves changed: keep the practice going.
                        _profile = updated;
                        RefreshKidHome();
                    }
                    else
                    {
                        UseProfile(updated);
                    }
                }
                else if (_profile is not null)
                {
                    ProfileButton.Content = $"{_profile.Avatar} {_profile.Name}";
                    RefreshKidHome();
                }
            }
            catch (ArgumentException ex)
            {
                status.Text = ex.Message;
            }
            catch (UnauthorizedAccessException)
            {
                status.Text = "The parent check has expired. Close this and open 🔒 Parent again.";
            }
            catch (IOException ex)
            {
                status.Text = ex.Message;
            }
        }

        ProfileMode Mode() => mode.SelectedIndex == 0 ? ProfileMode.Kid : ProfileMode.Adult;
        string Avatar() => avatar.SelectedItem as string ?? Profiles.Avatars[0];

        add.Click += async (_, _) => await Run(() => _profiles.CreateAsync(_parent, name.Text, Avatar(), Mode()), $"Added {Profiles.CleanName(name.Text)}.", s => s.Profiles[^1].Id);
        save.Click += async (_, _) =>
        {
            if (list.SelectedItem is ProfileItem { Profile: var p })
            {
                var hidden = Hidden().ToList();
                await Run(async () =>
                {
                    await _profiles.ChangeAsync(_parent, p.Id, name.Text, Avatar(), Mode());
                    return await _profiles.HideLevelsAsync(_parent, p.Id, hidden);
                }, "Saved.", _ => p.Id);
            }
        };
        delete.Click += async (_, _) =>
        {
            if (list.SelectedItem is not ProfileItem { Profile: var p })
            {
                return;
            }

            if (!confirmDelete)
            {
                confirmDelete = true;
                delete.Content = $"Really delete {p.Name} and their history?";
                return;
            }

            await Run(() => _profiles.DeleteAsync(_parent, p.Id), $"Deleted {p.Name}.", _ => null);
            if (_stores.Remove(p.Id, out var store))
            {
                store.Dispose();
            }
        };

        Fill(null);
        var dialog = new ContentDialog
        {
            XamlRoot = Content.XamlRoot,
            RequestedTheme = Root.RequestedTheme,
            Title = "🔒 家长 · Parent area",
            Content = new ScrollViewer
            {
                Content = new StackPanel
                {
                    Spacing = 12,
                    MinWidth = 400,
                    Children =
                    {
                        new TextBlock { Text = $"Up to {Profiles.MaxProfiles} players. Only a nickname and a picture; everything stays on this PC.", TextWrapping = TextWrapping.Wrap },
                        list, name, avatar, mode,
                        new TextBlock { Text = "Hide these levels from the kid's shelves", Margin = new Thickness(0, 4, 0, 0) },
                        hidePanel,
                        new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, Children = { save, add, delete } },
                        status,
                        new TextBlock { Text = "📈 练习记录 · Progress", Style = (Style)Application.Current.Resources["SubtitleTextBlockStyle"] },
                        progress,
                        tools, lockNow,
                    },
                },
            },
            CloseButtonText = "Done",
        };
        lockNow.Click += (_, _) =>
        {
            _parent.Close();
            dialog.Hide();
        };
        await dialog.ShowAsync();

        if (_closed)
        {
            return;
        }

        if (_profile is { } me && _profileList.All(p => p.Id != me.Id))
        {
            _profile = null;
            if (_profileList.Count > 1)
            {
                ShowPicker(cancellable: false);
            }
            else
            {
                UseProfile(_profileList[0]);
            }

            return;
        }

        if (_parentTools != (tools.IsChecked == true))
        {
            _parentTools = tools.IsChecked == true;
            ApplyLayout();
        }

        if (PickerPanel.Visibility == Visibility.Visible)
        {
            ShowPicker(cancellable: _profile is not null);
        }
    }
}
