<#
.SYNOPSIS
  End-to-end check of the published app with the fake piano (no MIDI hardware, no sound), driven by UI Automation.
.DESCRIPTION
  Starts PianoCoach.exe with PIANOCOACH_FAKE_PIANO=1 and checks, on the bundled default score:
    1. Find devices lists only the fake pianos (no USB/Bluetooth scan).
    2. "Fake piano" plays the section with one wrong note in pass 1, then clean passes: the report shows the goal
       reached and the wrong note.
    3. Demo while it is connected: the fake piano receives the demo's MIDI messages.
    4. "Fake piano, drops after playing": the "Piano disconnected" notice appears.
    5. Connecting again works.
    6. Import… through the system file picker: a non-MusicXML file shows an error; a compressed .mxl (container.xml
       rootfile) is imported, listed and loaded; Delete removes it again (list and disk). Imported scores go to a scratch
       folder of this run (PIANOCOACH_SCORES_DIR, honoured only in test mode), never the user's own scores.
    6c. From image/PDF… with a fake Audiveris (AUDIVERIS): progress, the proof-read review with title/level/tags, the
       catalog sidecar, the fixes in the Import menu, reload after an outside edit and re-import after a new Audiveris export.
    7. Tempo mode at 80% with one early, one late and one missed event and one wrong note.
    8. History: the finished wait and tempo sessions are listed and saved (PIANOCOACH_HISTORY_DIR, a scratch folder of
       this run, test mode only); Delete removes one, which stays removed after restarting the app; Clear all empties
       the list and the file.
    9. Profiles and kid mode (W16): the parent area opens only after the parent check (a wrong answer is refused); a kid
       profile is added; the picker switches to it; the kid home shows; the kid practises on the fake piano and gets
       the star result (no report, no red); the history is saved to the kid's file only; switching back to the adult
       profile shows none of the kid's sessions; after a restart (in the dark theme) the app starts on the picker.
  Saves a screenshot after each step to -Shots. Exits non-zero on the first failed check.
.EXAMPLE
  pwsh apps/windows/tests/ui/FakePianoE2E.ps1 -App out/PianoCoach/PianoCoach.exe -Shots out/ui-shots
#>
param(
    [Parameter(Mandatory)][string]$App,
    [string]$Shots = (Join-Path ([IO.Path]::GetTempPath()) 'pianocoach-ui')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type @'
using System; using System.Collections.Generic; using System.Text; using System.Runtime.InteropServices;
public static class PcWin {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  // A real key press and release (W17), delivered to the foreground window like typing.
  public static void Tap(char key, int holdMs) {
    keybd_event((byte)key, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(holdMs);
    keybd_event((byte)key, 0, 2 /* KEYEVENTF_KEYUP */, UIntPtr.Zero);
  }
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int w, int cx, uint flags);
  delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] static extern IntPtr GetWindow(IntPtr h, uint cmd);
  // The visible dialog (#32770) of one of the given processes whose owner chain leads to the app window `owner`. Only
  // the picker this app opened qualifies, never another program's dialog on a shared desktop.
  public static IntPtr FindDialog(int[] pids, IntPtr owner) {
    var found = IntPtr.Zero; var set = new HashSet<int>(pids);
    EnumWindows((h, l) => {
      uint pid; GetWindowThreadProcessId(h, out pid);
      var c = new StringBuilder(64); GetClassName(h, c, 64);
      if (set.Contains((int)pid) && c.ToString() == "#32770" && IsWindowVisible(h)) {
        for (var o = GetWindow(h, 4 /* GW_OWNER */); o != IntPtr.Zero; o = GetWindow(o, 4)) {
          if (o == owner) { found = h; return false; }
        }
      }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  delegate bool EnumChild(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr p, EnumChild e, IntPtr l);
  [DllImport("user32.dll")] static extern int GetDlgCtrlID(IntPtr h);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, string l);
  [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  // Types the path into the dialog's "File name" edit (control 1148) and presses Open (IDOK). UIA cannot drive the
  // picker when PickerHost.exe hosts it, so this uses plain window messages, which are marshalled across processes.
  public static bool PickFile(IntPtr dlg, string path) {
    var edit = IntPtr.Zero; var ok = IntPtr.Zero;
    EnumChildWindows(dlg, (h, l) => {
      var c = new StringBuilder(64); GetClassName(h, c, 64); var id = GetDlgCtrlID(h);
      if (id == 1148 && c.ToString() == "Edit" && edit == IntPtr.Zero) { edit = h; }
      if (id == 1 && c.ToString() == "Button" && ok == IntPtr.Zero) { ok = h; }
      return true;
    }, IntPtr.Zero);
    if (edit == IntPtr.Zero || ok == IntPtr.Zero) { return false; }
    SendMessage(edit, 0x000C /* WM_SETTEXT */, IntPtr.Zero, path);
    SendMessage(dlg, 0x0111 /* WM_COMMAND */, (IntPtr)1 /* IDOK */, ok);
    return true;
  }
}
'@
$AE = [System.Windows.Automation.AutomationElement]
$PC = [System.Windows.Automation.PropertyCondition]
New-Item -ItemType Directory -Force $Shots | Out-Null

function Wait-Until([scriptblock]$Condition, [int]$Seconds, [string]$What) {
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        try { $v = & $Condition; if ($v) { return $v } } catch { }
        Start-Sleep -Milliseconds 500
    }
    throw "Timed out after ${Seconds}s waiting for: $What`n  status: $(Text 'DeviceStatus')`n  activity: $(Text 'MidiActivity')`n  progress: $(Text 'ProgressText')"
}
function Find([string]$Id) {
    # FindFirst has been seen to return nothing for an element that is there (a later read finds it), so look a few times.
    for ($i = 0; $i -lt 5; $i++) {
        $e = $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::AutomationIdProperty, $Id)))
        if ($e) { return $e }
        Start-Sleep -Milliseconds 200
    }
}
# This run's app window, from its process's main window handle (a search of the whole desktop can stall on a window
# that is closing, such as the one of the app before a restart).
function App-Window {
    $proc.Refresh()
    if ($proc.MainWindowHandle -ne [IntPtr]::Zero) { $AE::FromHandle($proc.MainWindowHandle) }
}
function Text([string]$Id) { try { $e = Find $Id; if ($e) { $e.Current.Name } else { '' } } catch { '' } }
function Click([string]$Id) {
    $e = Wait-Until { Find $Id } 15 "button $Id"
    Wait-Until { $e.Current.IsEnabled } 15 "$Id enabled" | Out-Null
    $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Select-Item([string]$Id, [string]$Name) {
    $box = Find $Id
    $expand = $box.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    $expand.Expand()
    # Find and select together: a virtualized item can be recycled between the two, so try again.
    Wait-Until {
        $found = $box.FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))) |
            Where-Object { $_.Current.Name -eq $Name } | Select-Object -First 1
        if (-not $found) {
            # A long list (the song library) is virtualized: realize the item the way a scrolling user would.
            $containers = $box.GetCurrentPattern([System.Windows.Automation.ItemContainerPattern]::Pattern)
            $found = $containers.FindItemByProperty($null, $AE::NameProperty, $Name)
            if ($found) { $found.GetCurrentPattern([System.Windows.Automation.VirtualizedItemPattern]::Pattern).Realize() }
        }
        if ($found) {
            try { $found.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select(); $true }
            catch [System.Windows.Automation.ElementNotAvailableException] { $null }
        }
    } 10 "'$Name' in $Id" | Out-Null
    $expand.Collapse()
    Start-Sleep -Milliseconds 800
}
function Select-Device([string]$Name) { Select-Item 'DeviceBox' $Name }
# While the picked device is the connected one, Connect is disabled, says so and names the device; another pick enables it.
function Check-ConnectState([string]$Device, [string]$Other) {
    $b = Find 'ConnectButton'
    $state = Wait-Until { if (-not $b.Current.IsEnabled -and $b.Current.Name -eq 'Connected ✓') { $b.Current.HelpText } } 10 "Connect disabled while $Device is connected"
    Check ($state -eq "Connected to $Device" -and (Find 'DisconnectButton').Current.IsEnabled) "Connect is disabled and names the connected device ($state); Disconnect is enabled"
    Select-Device $Other
    $again = Wait-Until { if ($b.Current.IsEnabled -and $b.Current.Name -eq 'Connect') { $true } } 10 "Connect enabled for $Other"
    Select-Device $Device
    $off = Wait-Until { if (-not $b.Current.IsEnabled) { $true } } 10 "Connect disabled again for $Device"
    Check ($again -and $off) "picking $Other re-enables Connect, picking $Device back disables it"
}
# -Settle waits for the scene to be drawn: UIA sees a panel before its first frame reaches the window, and PrintWindow
# would otherwise capture the previous scene (or black, just after a start).
function Shot([string]$Name, [int]$Settle = 0) {
    if ($Settle) { Start-Sleep -Milliseconds $Settle }
    $h = [IntPtr]$script:Window.Current.NativeWindowHandle
    $r = New-Object PcWin+RECT
    [void][PcWin]::GetWindowRect($h, [ref]$r)
    $bmp = New-Object System.Drawing.Bitmap ($r.R - $r.L), ($r.B - $r.T)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $dc = $g.GetHdc()
    [void][PcWin]::PrintWindow($h, $dc, 2)
    $g.ReleaseHdc($dc)
    $path = Join-Path $Shots "$Name.png"
    $bmp.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose(); $bmp.Dispose()
    Write-Host "  screenshot $path"
}
function Check([bool]$Ok, [string]$What) {
    if (-not $Ok) { throw "Check failed: $What`n  status: $(Text 'DeviceStatus')`n  activity: $(Text 'MidiActivity')`n  progress: $(Text 'ProgressText')`n  report: $(Text 'ReportText')" }
    Write-Host "ok - $What"
}
function Find-Name([string]$Name) { $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, $Name))) }
function Score-Items {
    $box = Find 'ScoreBox'
    $expand = $box.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    $expand.Expand()
    Start-Sleep -Milliseconds 500
    $names = @($box.FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))) |
        ForEach-Object { $_.Current.Name })
    $expand.Collapse()
    Start-Sleep -Milliseconds 300
    return $names
}
function Library-Rows {
    $list = Find 'LibraryList'
    @($list.FindAll('Children', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))))
}
function History-Items {
    $list = Find 'HistoryList'
    , @($list.FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))) |
        ForEach-Object { $_.Current.Name })
}
function Saved-History {
    param([string]$Id = 'default')
    $file = Join-Path $historyDir "history-$Id.json"
    , @(if (Test-Path $file) { (Get-Content $file -Raw | ConvertFrom-Json).entries })
}
function Set-Text([string]$Id, [string]$Value) {
    (Wait-Until { Find $Id } 15 "text box $Id").GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($Value)
}
# Answers the parent check (W16) from its question, or wrongly with -Wrong.
function Answer-Gate([switch]$Wrong) {
    $q = Wait-Until { $t = Text 'GateQuestion'; if ($t -match '^(\d+) \+ (\d+)') { $t } } 15 'the parent check'
    $null = $q -match '^(\d+) \+ (\d+)'
    $sum = [int]$Matches[1] + [int]$Matches[2] + $(if ($Wrong) { 1 } else { 0 })
    Set-Text 'GateAnswer' "$sum"
    Click 'PrimaryButton'
    Start-Sleep -Milliseconds 800
}
# Scrolls the right-hand panel down to the history list (for the screenshots).
function Show-History {
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $e = $walker.GetParent((Find 'HistoryList'))
    while ($e -and -not $e.GetSupportedPatterns().Contains([System.Windows.Automation.ScrollPattern]::Pattern)) { $e = $walker.GetParent($e) }
    if ($e) { $e.GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern).SetScrollPercent(-1, 100); Start-Sleep -Milliseconds 500 }
}
# The system file dialog: in-process, or hosted by PickerHost.exe (Windows 11 runs Windows.Storage.Pickers out of process).
# Only this app's process and PickerHost processes started after Import… was clicked, and only a dialog owned by
# this app's window (see FindDialog).
function Find-Picker([int[]]$Before) {
    $hosts = @(Get-Process PickerHost -ErrorAction SilentlyContinue | Where-Object { $Before -notcontains $_.Id } | ForEach-Object Id)
    $h = [PcWin]::FindDialog([int[]](@($proc.Id) + $hosts), [IntPtr]$script:Window.Current.NativeWindowHandle)
    if ($h -ne [IntPtr]::Zero) { $h }
}
# Clicks Import… (or an item of its menu, such as From image/PDF…) and picks $Path in the system file dialog.
function Import-File([string]$Path, [string]$MenuItem = '') {
    $before = [int[]]@(Get-Process PickerHost -ErrorAction SilentlyContinue | ForEach-Object Id)
    if ($MenuItem) { Import-Menu | Out-Null; (Wait-Until { Find-Name $MenuItem } 10 "the $MenuItem menu item").GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke() }
    else { Click 'ImportButton' }
    $dialog = Wait-Until { Find-Picker $before } 60 'the file picker'
    Wait-Until { [PcWin]::PickFile($dialog, $Path) } 15 'the File name box and Open button' | Out-Null
    Wait-Until { -not (Find-Picker $before) } 15 'the file picker to close' | Out-Null
}
# A MusicXML import asks for the library details (docs/ux.md); adds it under the English title $En (file name titles).
function Accept-Import([string]$En) {
    Wait-Until { Find-Name 'Add score' } 60 'the Add score dialog' | Out-Null
    Set-Text 'OmrTitleZh' ''
    Set-Text 'OmrTitleEn' $En
    Click 'PrimaryButton'
}
function Value([string]$Id) { (Wait-Until { Find $Id } 15 "box $Id").GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).Current.Value }
# A compressed MusicXML (.mxl): the score is found through META-INF/container.xml, not by its name.
# Opens the Import… split button's menu (image/PDF recognition and the fixes) and returns its expand/collapse pattern.
function Import-Menu {
    $b = Wait-Until { $e = Find 'ImportButton'; if ($e -and $e.Current.IsEnabled) { $e } } 15 'Import… enabled'
    $menu = $b.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    $menu.Expand()
    $menu
}
function New-Mxl([string]$Path, [string]$Xml) {
    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    $zip = [System.IO.Compression.ZipFile]::Open($Path, 'Create')
    try {
        foreach ($entry in @(
                @('mimetype', 'application/vnd.recordare.musicxml'),
                @('META-INF/container.xml', '<?xml version="1.0" encoding="UTF-8"?><container><rootfiles><rootfile full-path="music/piece.xml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>'),
                @('music/piece.xml', $Xml))) {
            $w = New-Object System.IO.StreamWriter ($zip.CreateEntry($entry[0]).Open()), (New-Object System.Text.UTF8Encoding $false)
            $w.Write($entry[1]); $w.Dispose()
        }
    }
    finally { $zip.Dispose() }
}

$defaultScore = Get-Content (Join-Path (Split-Path $App) 'Scores\c-major-scale.musicxml') -Raw
$work = Join-Path ([IO.Path]::GetTempPath()) "pianocoach-e2e-$PID"
New-Item -ItemType Directory -Force $work | Out-Null

# Imported scores go to a scratch folder of this run (test mode only), not the user's %LOCALAPPDATA%\PianoCoach\Scores.
$scores = Join-Path $work 'scores'
$env:PIANOCOACH_FAKE_PIANO = '1'
$env:PIANOCOACH_SCORES_DIR = $scores
# Practice history likewise goes to this run's folder (PIANOCOACH_HISTORY_DIR, test mode only).
$historyDir = Join-Path $work 'history'
$env:PIANOCOACH_HISTORY_DIR = $historyDir
# A stand-in for a checkout of the private lingshf/scores repo (PIANOCOACH_PRIVATE_SCORES): one piece, read in place.
$private = Join-Path $work 'private-scores'
New-Item -ItemType Directory -Force (Join-Path $private 'scores') | Out-Null
Copy-Item (Join-Path (Split-Path $App) 'Scores\twinkle.musicxml') (Join-Path $private 'scores\e2e-private.musicxml')
$privateCatalog = Get-Content (Join-Path (Split-Path $App) 'Library\catalog.json') -Raw -Encoding utf8 | ConvertFrom-Json
$privateCatalog.pieces = @([ordered]@{
        id = 'e2e-private'; title = @{ zh = '私人曲'; en = 'Private Tune'; pinyin = 'si ren qu' }
        composer = @{ zh = '某人'; en = 'Someone'; pinyin = 'mou ren' }; level = 6; tags = @('modern'); key = 'C major'; metre = '4/4'
        tempo = 100; measures = 4; durationSeconds = 10; source = 'private'; file = 'scores/e2e-private.musicxml'
        licence = @{ name = 'All rights reserved (personal copy)'; url = '' }; attribution = 'Someone, Private Tune · personal copy'
    })
$privateCatalog | ConvertTo-Json -Depth 20 | Set-Content (Join-Path $private 'catalog.json') -Encoding utf8
$env:PIANOCOACH_PRIVATE_SCORES = $private
# From image/PDF… runs the real tools/omr/omr.py (shipped with the app) against a fake Audiveris: it reports progress,
# then writes the bundled twinkle.musicxml as the "recognised" score and a stand-in Audiveris book.
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..\..')).Path
$python = (Get-Command python -ErrorAction Stop).Source
$shim = Join-Path $work 'fake-audiveris.cmd'
Set-Content $shim "@`"$python`" `"$(Join-Path $repo 'tools\omr\tests\fake_audiveris.py')`" %*" -Encoding ascii
$env:AUDIVERIS = $shim
$env:FAKE_AUDIVERIS = @{
    lines  = @('INFO  [{stem}] Book 100 | 1 sheet in {stem}', 'INFO  [{stem}] StepMonitoring 50 | HEADS', 'INFO  [{stem}] StepMonitoring 50 | SYMBOLS')
    sleep  = 4
    copies = @{ '{stem}.musicxml' = (Join-Path (Split-Path $App) 'Scores\twinkle.musicxml') }
    files  = @{ '{stem}.omr' = 'book' }
} | ConvertTo-Json -Compress
$proc = Start-Process -FilePath $App -PassThru
try {
    $script:Window = Wait-Until { App-Window } 60 'the app window'
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 60 'the default score to load' | Out-Null

    # 1. Test mode lists only fake pianos.
    Click 'RefreshButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Test mode*' } 15 'test-mode device list' | Out-Null
    Check $true 'Find devices lists fake pianos (and the computer keyboard) only, without a USB/Bluetooth scan'

    # 2. Practice with a wrong note until the goal is reached.
    Select-Device 'Fake piano (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -eq 'Connected: Fake piano (test). The demo plays on the piano.' } 15 'connected' | Out-Null
    Wait-Until { (Text 'MidiActivity') -like 'Receiving:*' } 15 'notes arriving' | Out-Null
    Shot '1-practising'
    Wait-Until { (Text 'ProgressText') -like 'Finished*' } 180 'the goal to be reached' | Out-Null
    $report = Text 'ReportText'
    Check ($report -match 'goal reached') "report shows the goal reached`n$report"
    Check ($report -match 'pass 1: 1 wrong note') 'report shows the wrong note in pass 1'
    Check ($report -match 'Wrong\s+1\b') 'exactly one wrong note'
    $wait = Wait-Until { (History-Items) | Where-Object { $_ -like '* · Wait · goal reached*1 wrong*' } } 15 'the finished session in the history'
    Check ($true) "the finished wait session is in the history list: $wait"
    Shot '2-goal-reached'
    Check-ConnectState 'Fake piano (test)' 'Computer keyboard (QWERTY)'

    # 3. With a piano connected the demo plays on it (D8/R7): the fake piano records it, ending with All Notes Off.
    # Locally, about 1 run in 8 the button got a second click (from no call of this script) that stops the demo
    # ("Stopped by: Stop demo button"). That case alone is retried once and reported; the count check stays exact.
    $demoRuns = 0
    do {
        $demoRuns++
        Click 'DemoButton'
        $out = Wait-Until { $t = Text 'MidiActivity'; if ($t -match 'fake piano received (\d+) MIDI') { [int]$Matches[1] } } 180 'the demo to finish'
        $why = Text 'MidiActivity'
        $doubled = $why -match 'Stopped by: Stop demo button'
        if ($doubled) { Write-Host "note: the demo was stopped by an extra button click the script did not make ($why); playing it again" }
    } while ($doubled -and $demoRuns -lt 2)
    Check (-not $doubled -and $why -match 'Stopped by: end') "the demo played to its end: $why"
    $expected = 2 * ([regex]::Matches($defaultScore, '<pitch>').Count - [regex]::Matches($defaultScore, '<tie type="stop"').Count)
    Check ($out -eq $expected) "demo-out: the fake piano received $out messages (a note-on and note-off for each of the score's $($expected / 2) notes)"
    Check ($why -match 'MIDI note messages and 1 All Notes Off\.') "the demo ended with exactly one All Notes Off (CC123) to the piano: $why"
    Shot '3-demo-out'

    # 3b. Disconnecting during the demo stops it; the piano gets its held notes released and All Notes Off on closing.
    Click 'DemoButton'
    Wait-Until { (Text 'DemoButton') -match 'Stop demo' } 30 'the second demo to play' | Out-Null
    Start-Sleep -Milliseconds 800
    Click 'DisconnectButton'
    $closing = Wait-Until { $t = Text 'MidiActivity'; if ($t -like 'Disconnected: on closing*') { $t } } 15 'the disconnect'
    Check ($closing -match 'received \d+ MIDI note messages and [1-9]\d* All Notes Off') "disconnecting mid-demo sends All Notes Off to the piano: $closing"
    Wait-Until { (Text 'DemoButton') -notmatch 'Stop|Cancel' } 15 'the demo to stop' | Out-Null
    Check $true 'the demo stopped with the disconnect'

    # 4. A dropped connection is reported.
    Select-Device 'Fake piano, drops after playing (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Lost connection to Fake piano, drops after playing*' } 180 'the lost device' | Out-Null
    $b = Find 'ConnectButton'
    Check ((Wait-Until { if ($b.Current.IsEnabled -and -not (Find 'DisconnectButton').Current.IsEnabled) { $true } } 10 'Connect enabled after the loss') -eq $true) 'a dropped connection re-enables Connect and disables Disconnect'
    $notice = Wait-Until { $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Piano disconnected'))) } 10 'the Piano disconnected notice'
    Check ($null -ne $notice) 'Piano disconnected notice shown'
    Shot '4-lost'

    # 5. Reconnect.
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Connected: Fake piano, drops after playing*' } 15 'reconnected' | Out-Null
    Check $true 'reconnect after the loss'
    Shot '5-reconnected'

    # 5a. A piano that refuses MIDI from this PC (an unpaired FP-10): the demo is never silent, it plays on the PC and
    # the app says why.
    Select-Device 'Fake piano, refuses MIDI from this PC (test)'
    Click 'ConnectButton'
    $refused = Wait-Until { $t = Text 'DeviceStatus'; if ($t -like 'Connected: Fake piano, refuses MIDI from this PC (test). The demo plays on this PC: it only takes MIDI from a paired PC*') { $t } } 15 'the refusing piano'
    Check ($null -ne $refused) "the refusing piano is connected and the demo goes to the PC: $refused"
    Click 'DemoButton'
    $onPc = Wait-Until { $t = Text 'LastResultText'; if ($t -like 'Demo playing on this PC*') { $t } } 30 'the demo on the PC'
    $warn = $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Demo plays on this PC')))
    Check ($null -ne $onPc -and $null -ne $warn) "the refused demo plays on this PC with a notice: $onPc"
    Shot '5a-demo-on-pc'
    Click 'DemoButton'
    Wait-Until { (Text 'DemoButton') -eq '▶ Demo' } 15 'the demo stopped' | Out-Null

    # 5b. W17: the computer keyboard as the piano. The right hand of the scale is played with real key presses only
    # (A S D F G H J K = C4–C5), through the same input path and rules as a piano, until the goal is reached.
    Select-Device 'Computer keyboard (QWERTY)'
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -eq 'Connected: Computer keyboard (QWERTY). Play with the letter keys; the demo plays on this PC.' } 15 'the computer keyboard' | Out-Null
    $map = Text 'KeyMapText'
    Check ($map -eq 'Keys: A W S E D F T G Y H U J K = C4–C5 · Z/X octave down/up') "the key map is shown: $map"
    Check-ConnectState 'Computer keyboard (QWERTY)' 'Fake piano (test)'
    Select-Item 'HandsBox' 'Right'
    (Find 'GoalBox').GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue(1)
    Click 'RestartButton'
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 15 'a new right-hand session' | Out-Null
    function Type-Keys([string]$Keys) {
        [void][PcWin]::SetForegroundWindow([IntPtr]$script:Window.Current.NativeWindowHandle)
        (Find 'DisconnectButton').SetFocus()
        Start-Sleep -Milliseconds 300
        foreach ($k in $Keys.ToCharArray()) { [PcWin]::Tap($k, 60); Start-Sleep -Milliseconds 120 }
    }
    Type-Keys 'X'
    $up = Wait-Until { $t = Text 'KeyMapText'; if ($t -like '*C5–C6*') { $t } } 10 'the octave up'
    Type-Keys 'Z'
    Wait-Until { (Text 'KeyMapText') -like '*C4–C5*' } 10 'the octave back down' | Out-Null
    Check $true "X and Z shift the octave up ($up) and back down"
    Type-Keys 'ASDFGHJKKJHGFDSA'
    Wait-Until { (Text 'ProgressText') -like 'Finished*' } 30 'the keyboard-only piece to be finished' | Out-Null
    $report = Text 'ReportText'
    Check ($report -match 'goal reached' -and $report -notmatch 'wrong note') "a short piece is completed with the computer keyboard only, no wrong notes`n$report"
    Check ((Text 'MidiActivity') -match 'velocity 80\)') "keyboard notes have the fixed velocity: $(Text 'MidiActivity')"
    Shot '5b-computer-keyboard' -Settle 500
    Select-Item 'HandsBox' 'Both'
    (Find 'GoalBox').GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue(3)

    # 6. Import through the real file picker: a non-MusicXML file shows an error, a compressed .mxl is added, then deleted.
    $tag = [guid]::NewGuid().ToString('N').Substring(0, 8)
    Click 'DisconnectButton'
    $bad = Join-Path $work "e2e-not-a-score-$tag.xml"
    Set-Content $bad '<?xml version="1.0" encoding="UTF-8"?><html><body>not a score</body></html>' -Encoding utf8
    Import-File $bad
    Wait-Until { Find-Name "Could not import `"e2e-not-a-score-$tag.xml`"" } 30 'the import error notice' | Out-Null
    Check $true 'importing a non-MusicXML file shows a visible error'

    # R8.3: a score whose repeats cannot be expanded unambiguously is rejected with a clear import error.
    $fixtures = Join-Path $PSScriptRoot '..\..\..\..\fixtures\complex'
    $rejected = Join-Path $work "e2e-rejected-$tag.musicxml"
    Copy-Item (Join-Path $fixtures 'rejected\volta-without-repeat.musicxml') $rejected
    Import-File $rejected
    Wait-Until { Find-Name "Could not import `"e2e-rejected-$tag.musicxml`"" } 60 'the rejected-score notice' | Out-Null
    $why = Wait-Until { @($script:Window.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }) -like '*volta group without a backward repeat*' } 15 'the rejection reason'
    Check ([bool]$why) 'a score with an ambiguous repeat structure is rejected with a visible reason (R8.3)'
    Check (-not (Test-Path (Join-Path $scores "e2e-rejected-$tag.musicxml"))) 'a rejected score is not stored'

    # R8: a score with nested repeats is practised in performance order; repeated measures name their time through.
    $nested = Join-Path $work "e2e-nested-$tag.musicxml"
    Copy-Item (Join-Path $fixtures 'scores\synthetic-nested-repeats.musicxml') $nested
    Import-File $nested
    Accept-Import "e2e-nested-$tag"
    Wait-Until { Find-Name 'Score imported' } 60 'the nested-repeats import' | Out-Null
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 30 'the nested-repeats score to load' | Out-Null
    $passBox = Wait-Until { $b = Find 'FromPassBox'; if ($b -and -not $b.Current.IsOffscreen) { $b } } 15 'the section Time box'
    Check ($null -ne $passBox) 'a score with repeats offers the time through the section start measure'
    $section = Find 'SectionCheck'
    $section.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    foreach ($b in @(@('ToBox', 3), @('FromBox', 2), @('FromPassBox', 2))) {
        (Find $b[0]).GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue($b[1])
    }
    $label = Wait-Until { $t = Text 'ProgressText'; if ($t -like '*measure 2 (2nd time)*') { $t } } 15 'the section to start at the second time through measure 2'
    Check ([bool]$label) "a section starts at the chosen time through a repeated measure, named in performance order ($label)"
    Shot '6-nested-repeats'
    $section.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Click 'DeleteScoreButton'
    Click 'PrimaryButton'
    Wait-Until { (Score-Items) -notcontains "e2e-nested-$tag (imported)" } 15 'the nested-repeats score to be removed' | Out-Null

    # R8.11 (W15): a long score follows the current measure, pauses following on a manual scroll and resumes on 跟随.
    $long = Join-Path $work "e2e-follow-$tag.musicxml"
    Copy-Item (Join-Path $fixtures 'scores\fur-elise.musicxml') $long
    Import-File $long
    Accept-Import "e2e-follow-$tag"
    Wait-Until { @($script:Window.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }) -like "*e2e-follow-$tag.musicxml*is now in the score list*" } 90 'the long-score import' | Out-Null
    Wait-Until { ((Text 'ProgressText') -like 'Pass 1*') -and (Find 'ImportButton').Current.IsEnabled } 30 'the long score to load' | Out-Null
    $scroll = (Find 'ScoreScroller').GetCurrentPattern([System.Windows.Automation.ScrollPattern]::Pattern)
    function Scroll-Percent { $scroll.Current.VerticalScrollPercent }
    # A collapsed button leaves the automation tree.
    function Follow-Hidden { $b = Find 'FollowButton'; -not $b -or $b.Current.IsOffscreen }
    Check ((Scroll-Percent) -le 1) "the long score starts at the top ($(Scroll-Percent)%)"
    $section.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    foreach ($b in @(@('ToBox', 80), @('FromBox', 70))) {
        (Find $b[0]).GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue($b[1])
    }
    Wait-Until { (Text 'ProgressText') -like '*measure 70*' } 15 'the section to start at measure 70' | Out-Null
    $down = Wait-Until { $v = Scroll-Percent; if ($v -gt 20) { $v } } 15 'the score to follow to measure 70'
    Check ([bool]$down) "section practice jumps the score to the section start and highlights its measure ($down%)"
    Check (Follow-Hidden) 'the Follow button is hidden while following'
    Shot '7-follow-section'
    $scroll.SetScrollPercent(-1, 0)
    $paused = Wait-Until { $b = Find 'FollowButton'; if ($b -and -not $b.Current.IsOffscreen) { $b } } 15 'following to pause after a manual scroll'
    Start-Sleep -Milliseconds 500
    Check ($paused -and (Scroll-Percent) -le 1) "a manual scroll pauses following and shows 跟随 ($(Scroll-Percent)%)"
    Shot '7-follow-paused'
    Click 'FollowButton'
    $back = Wait-Until { $v = Scroll-Percent; if ($v -gt 20) { $v } } 15 'the score to return to the current measure'
    Check ([bool]$back -and (Follow-Hidden)) "跟随 resumes following at the current measure ($back%)"
    $section.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Wait-Until { (Text 'ProgressText') -like '*measure 0, beat 1*' } 15 'the whole piece to start at the pickup' | Out-Null
    Click 'DemoButton'
    # ScoreView reports the followed measure's page and whether it and the next system are in view.
    $page = Wait-Until { $h = (Find 'ScoreScroller').Current.HelpText; if ($h -match 'on page ([2-9]) of \d+; current and next system visible') { $h } } 240 'the demo to follow onto the next page'
    Check ([bool]$page -and (Scroll-Percent) -gt 5) "the demo follows the playing measure onto a later page with its next system in view: $page ($(Scroll-Percent)%)"
    Shot '7-follow-demo'
    # Follow layout at the CI size and a large one: everything drawn for the current system (its staves plus the space
    # up to its neighbours, where slurs, ornaments, dynamics and pedal marks go) is inside the score view, which is
    # inside the window; the large view shows at least two whole systems. The zoom follows the view, so it re-lays out.
    $h = [IntPtr]$script:Window.Current.NativeWindowHandle
    $scale = [PcWin]::GetDpiForWindow($h) / 96.0
    $r = New-Object PcWin+RECT; [void][PcWin]::GetWindowRect($h, [ref]$r)
    foreach ($size in @(@(1044, 780, 1), @(1920, 1080, 2))) {
        [void][PcWin]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, [int]($size[0] * $scale), [int]($size[1] * $scale), 0x0016)
        $state = Wait-Until {
            $t = (Find 'ScoreScroller').Current.HelpText
            if ($t -match 'current system (-?\d+)-(-?\d+) of (\d+); (\d+) systems in view' -and [int]$Matches[1] -ge 0 -and
                [int]$Matches[2] -le [int]$Matches[3] -and [int]$Matches[4] -ge $size[2]) { $t }
        } 20 "the whole current system in view at $($size[0])x$($size[1])"
        $win = $script:Window.Current.BoundingRectangle
        $view = (Find 'ScoreScroller').Current.BoundingRectangle
        $inside = $view.Left -ge $win.Left -and $view.Top -ge $win.Top -and $view.Right -le $win.Right + 1 -and $view.Bottom -le $win.Bottom + 1
        Check $inside "follow at $($size[0])x$($size[1]): the current system is whole in the score view, which is in the window ($state)"
        Shot "7-follow-$($size[0])x$($size[1])" 500
    }
    # Zoom at the CI size: the − / % / + buttons re-render at 50%, 100% and 200% and follow keeps the current system whole.
    [void][PcWin]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, [int](1044 * $scale), [int](780 * $scale), 0x0016)
    foreach ($z in @(@('ZoomOutButton', 50), @('ZoomResetButton', 100), @('ZoomInButton', 200))) {
        $want = $z[1]
        $state = Wait-Until {
            $t = (Find 'ScoreScroller').Current.HelpText
            if ($t -match "zoom $want%" -and $t -match 'current system (-?\d+)-(-?\d+) of (\d+)' -and [int]$Matches[1] -ge 0 -and
                [int]$Matches[2] -le [int]$Matches[3]) { $t }
            elseif ((Find $z[0]).Current.IsEnabled) { Click $z[0] }
        } 60 "zoom $want% with the current system in view"
        Check ([bool]$state -and (Text 'ZoomResetButton') -like "Zoom $want%*") "zoom $($want)%: re-rendered and the current system is whole in view ($state)"
        Shot "7-zoom-$want" 500
    }
    Click 'ZoomResetButton'
    Wait-Until { if ((Find 'ScoreScroller').Current.HelpText -match 'zoom 100%') { $true } } 20 'zoom back to 100%' | Out-Null
    [void][PcWin]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, $r.R - $r.L, $r.B - $r.T, 0x0016)
    Click 'DemoButton'
    Wait-Until { (Text 'DemoButton') -notmatch 'Stop|Cancel' } 15 'the follow demo to stop' | Out-Null
    Click 'DeleteScoreButton'
    Click 'PrimaryButton'
    Wait-Until { (Score-Items) -notcontains "e2e-follow-$tag (imported)" } 15 'the long score to be removed' | Out-Null

    $mxl = Join-Path $work "e2e-import-$tag.mxl"
    New-Mxl $mxl (Get-Content (Join-Path (Split-Path $App) 'Scores\twinkle.musicxml') -Raw)
    Import-File $mxl
    Wait-Until { Find-Name 'Add score' } 60 'the Add score dialog' | Out-Null
    $prefill = (Value 'OmrTitleZh'), (Value 'OmrTitleEn'), (Value 'OmrComposerEn')
    Check (($prefill -join '|') -eq '小星星|Twinkle, Twinkle, Little Star|Traditional') "the import form is prefilled with both titles and the composer from the file ($($prefill -join ' | '))"
    Set-Text 'OmrComposerZh' '传统'
    Accept-Import "e2e-import-$tag"
    Wait-Until { Find-Name 'Score imported' } 60 'the import success notice' | Out-Null
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 30 'the imported score to load' | Out-Null
    # The drop-down's items are read while it is open; a read can come back incomplete, so look again until it lists it.
    $listed = Wait-Until { if ((Score-Items) -contains "e2e-import-$tag (imported)") { $true } } 15 'the imported score in the list'
    Check $listed 'a compressed .mxl (container.xml rootfile) is imported, listed and loaded'
    Shot '6-imported'
    $stored = Join-Path $scores "e2e-import-$tag.musicxml"
    Check ((Test-Path $stored) -and -not (Get-ChildItem $scores -Filter *.partial)) 'the imported copy is a complete file in the test scores folder'
    $meta = Get-Content (Join-Path $scores "e2e-import-$tag.meta.json") -Raw | ConvertFrom-Json
    Check ($meta.composer.en -eq 'Traditional' -and $meta.composer.zh -eq '传统' -and $meta.origin -eq 'musicxml') "a MusicXML import keeps its composer in the sidecar: $($meta | ConvertTo-Json -Compress)"
    Click 'DeleteScoreButton'
    Click 'PrimaryButton'
    Wait-Until { (Score-Items) -notcontains "e2e-import-$tag (imported)" } 15 'the imported score to be removed' | Out-Null
    Check (-not (Test-Path $stored)) 'deleting the imported score removes it from the list and from disk'

    # 6c. From image/PDF… (OMR): progress, then the proof-read review with library details; Add stores the score and
    # its catalog sidecar. Outside edits reload it at the same place, and a new export from Audiveris re-imports it.
    Import-File (Join-Path $repo 'fixtures\omr\twinkle.png') 'From image/PDF…'
    Wait-Until { Find-Name 'Reading "twinkle.png"' } 60 'the recognition progress dialog' | Out-Null
    Wait-Until { (@($script:Window.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }) -like 'Recognising:*') } 30 'recognition progress' | Out-Null
    Check $true 'From image/PDF… shows the recognition progress'
    Shot '6c-omr-progress'
    Wait-Until { Find-Name 'Recognised score' } 90 'the review dialog' | Out-Null
    Check ([bool](Find-Name 'Check the score against the original')) 'the review dialog asks to proof-read the score against the original'
    $omrTitle = "Twinkle OMR $tag"
    Set-Text 'OmrTitleZh' '小星星'
    Set-Text 'OmrTitleEn' $omrTitle
    Select-Item 'OmrLevel' '1'
    Set-Text 'OmrTags' 'Folk, kids'
    Shot '6d-omr-review' 500
    Click 'PrimaryButton'
    $omrName = "小星星 · $omrTitle (imported)"
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 30 'the recognised score to load' | Out-Null
    $listed = Wait-Until { if ((Score-Items) -contains $omrName) { $true } } 15 'the recognised score in the list'
    $omrStored = Join-Path $scores "$omrTitle.musicxml"
    $meta = Get-Content (Join-Path $scores "$omrTitle.meta.json") -Raw | ConvertFrom-Json
    Check ($listed -and (Test-Path $omrStored) -and $meta.title.zh -eq '小星星' -and $meta.level -eq 1 -and ($meta.tags -join ',') -eq 'folk,kids' -and $meta.source -eq 'imported' -and $meta.origin -eq 'omr') "the recognised score is added with its title, level and tags: $($meta | ConvertTo-Json -Compress)"
    Shot '6e-omr-added' 500
    # M0 #69 R2: the library row names an imported piece's Chinese title once.
    Click 'LibraryButton'
    Set-Text 'LibrarySearch' $omrTitle
    $row = Wait-Until { $r = @(Library-Rows); if ($r.Count -eq 1) { $r[0] } } 10 'the recognised score in the library'
    $rowName = $row.Current.Name
    Check ($rowName -like "小星星 · $omrTitle — *imported" -and ([regex]::Matches($rowName, '小星星')).Count -eq 1) "the library row names both titles once: $rowName"
    Click 'CloseButton'
    Wait-Until { -not (Find 'LibraryList') } 10 'the library to close' | Out-Null

    $fix = Import-Menu
    $items = Wait-Until { $m = Find-Name 'Edit in MuseScore…'; $a = Find-Name 'Fix recognition in Audiveris…'; if ($m -and $a -and $m.Current.IsEnabled -and $a.Current.IsEnabled -and (Find-Name 'Save MusicXML as…')) { $true } } 10 'the fixes in the Import menu'
    Check $items 'for an imported score the Import menu offers fixing in MuseScore and Audiveris, and Save as'
    $fix.Collapse()
    Start-Sleep -Milliseconds 500

    # An outside edit (as MuseScore would save it): the score reloads, keeping the place.
    $edited = (Get-Content $omrStored -Raw) -replace '<step>C</step>', '<step>D</step>'
    [IO.File]::WriteAllText("$omrStored.tmp", $edited); Move-Item -Force "$omrStored.tmp" $omrStored
    Wait-Until { Find-Name "Reloaded `"小星星 · $omrTitle`"" } 30 'the reload notice' | Out-Null
    Check $true 'an outside edit of the stored score reloads it'
    Shot '6g-omr-reloaded' 500
    # A new export from Audiveris (after a fix there) replaces the stored score.
    $scale = Get-Content (Join-Path (Split-Path $App) 'Scores\c-major-scale.musicxml') -Raw
    [IO.File]::WriteAllText($meta.export, $scale)
    Wait-Until { if ((Get-Content $omrStored -Raw) -eq $scale) { $true } } 30 'the re-import from the Audiveris export' | Out-Null
    Wait-Until { Find-Name "Reloaded `"小星星 · $omrTitle`"" } 30 'the reload after the re-import' | Out-Null
    Check $true 'a new MusicXML export from Audiveris is re-imported and reloaded'

    # Quick fix in the app: pick the first note, raise it a semitone, make it a half note (the measure is flagged), undo
    # the duration, save. The stored MusicXML gets the sharp and stable note ids.
    Import-Menu | Out-Null
    $quick = Wait-Until { Find-Name 'Quick fix in Piano Coach' } 10 'the quick fix menu item'
    $quick.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { (Text 'QuickFixNote') -like 'Measure 1: C4, quarter*' } 30 'quick fix on the first note' | Out-Null
    function Tap-Vk([int[]]$Keys) {
        [void][PcWin]::SetForegroundWindow([IntPtr]$script:Window.Current.NativeWindowHandle)
        (Find 'ZoomResetButton').SetFocus()
        Start-Sleep -Milliseconds 300
        foreach ($k in $Keys) { [PcWin]::Tap([char]$k, 60); Start-Sleep -Milliseconds 300 }
    }
    Tap-Vk 0x26 # Up
    Wait-Until { (Text 'QuickFixNote') -like 'Measure 1: C♯4, quarter*unsaved*' } 15 'the note raised to C#4' | Out-Null
    Tap-Vk 0x32 # 2: half note
    Wait-Until { (Text 'QuickFixIssues') -like '*measure 1 has 5 of 4 beats (too long)*' } 15 'the overfull measure flagged' | Out-Null
    Check $true 'quick fix raises a note with ↑ and flags a measure made too long with 2 (half note)'
    Shot '6h-quick-fix' 800
    Click 'QuickFixUndo'
    Wait-Until { (Text 'QuickFixIssues') -eq '' -and (Text 'QuickFixNote') -like 'Measure 1: C♯4, quarter*' } 15 'the duration undone' | Out-Null
    Click 'QuickFixSave'
    $saved = Wait-Until { $x = Get-Content $omrStored -Raw; if ($x -match '<accidental>sharp</accidental>' -and $x -match 'id="pcn') { $x } } 15 'the fixes saved'
    Check ($saved -match '<step>C</step><alter>1</alter><octave>4</octave>' -or $saved -match '<step>C</step>\s*<alter>1</alter>\s*<octave>4</octave>') 'Save writes the fixed pitch and note ids to the stored MusicXML'
    Click 'QuickFixDone'
    Wait-Until { -not (Find 'QuickFixPanel') -or (Find 'QuickFixPanel').Current.IsOffscreen } 10 'quick fix closed' | Out-Null
    Check $true 'Done leaves quick fix'
    Click 'DeleteScoreButton'
    Click 'PrimaryButton'
    Wait-Until { (Score-Items) -notcontains $omrName } 15 'the recognised score to be removed' | Out-Null
    Check (-not (Test-Path $omrStored) -and -not (Test-Path (Join-Path $scores "$omrTitle.meta.json"))) 'deleting it removes the score and its sidecar'

    Click 'AboutButton'
    $names = Wait-Until {
        $n = @($script:Window.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name })
        if ($n -like 'Verovio 6.4.1*') { , $n }
    } 30 'the About dialog'
    Check (@($names -like 'Verovio 6.4.1 · GNU LGPL-3.0*').Count -eq 1) 'About lists Verovio 6.4.1 under LGPL-3.0'
    Check (@($names -like 'This copy: *verovio*').Count -eq 1) 'About shows the shipped verovio-source.txt'
    $notices = Wait-Until { Find 'VerovioNotices' } 15 'the Verovio notices expander'
    $notices.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
    $text = Wait-Until {
        $t = @($notices.FindAll('Descendants', [System.Windows.Automation.Condition]::TrueCondition) | ForEach-Object { $_.Current.Name }) -like '*Hong Jiang*'
        if ($t) { $t[0] }
    } 15 'the notices text'
    $missing = @('Craig Stuart Sapp', 'Arseny Kapoulkine', 'Copyright (c) 2010 Hong Jiang', 'Thomas Fussell', 'Paul Walker',
        'Michael Barr', 'Toni Ronkko', 'SIL OPEN FONT LICENSE Version 1.1') | Where-Object { -not $text.Contains($_) }
    Check (-not $missing) "About shows the shipped notices of every component compiled into Verovio (missing: $missing)"
    Shot '7-about'
    Click 'CloseButton'

    # The song library (D12): both titles, pinyin search and tag filters; opening a piece loads it with its attribution.
    $current = (Find 'ScoreBox').GetCurrentPattern([System.Windows.Automation.SelectionPattern]::Pattern).Current.GetSelection()[0].Current.Name
    Click 'LibraryButton'
    $count = Wait-Until { $t = Text 'LibraryCount'; if ($t -match '^(\d+) of \1 pieces$') { $t } } 15 'the library with every piece'
    $all = [int]($count -replace ' of.*')
    Check ($all -ge 40) "the library lists the catalog: $count"
    Set-Text 'LibrarySearch' 'mlh'
    $rows = Wait-Until { $r = @(Library-Rows); if ($r.Count -eq 1) { , $r } } 10 "the pinyin initials 'mlh' to leave one piece"
    Check ($rows[0].Current.Name -like 'Jasmine Flower · 茉莉花 — *') "pinyin initials find 茉莉花 with both titles: $($rows[0].Current.Name)"
    Set-Text 'LibrarySearch' 'srq'
    $rows = Wait-Until { $r = @(Library-Rows); if ($r.Count -eq 1) { , $r } } 10 "'srq' to find the private piece"
    Check ($rows[0].Current.Name -like 'Private Tune · 私人曲 — *private*') "a piece from the private scores checkout is in the library: $($rows[0].Current.Name)"
    Set-Text 'LibrarySearch' ''
    (Wait-Until { Find 'Tag-japan' } 10 'the Japan tag').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    $japan = Wait-Until { $t = Text 'LibraryCount'; if ($t -match '^(\d+) of') { if ([int]$Matches[1] -lt $all -and [int]$Matches[1] -gt 0) { $t } } } 10 'the Japan tag to narrow the list'
    Check ([bool]$japan) "a tag filter narrows the library: $japan"
    Shot '7b-library' 800
    (Find 'Tag-japan').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Set-Text 'LibrarySearch' 'satie'
    $row = Wait-Until { $r = @(Library-Rows); if ($r.Count -eq 1) { $r[0] } } 10 "'satie' to leave one piece"
    $row.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Click 'PrimaryButton'
    $credit = Wait-Until { $t = Text 'ScoreAttribution'; if ($t) { $t } } 60 'the Gymnopédie attribution'
    Check ($credit -eq 'Satie, Gymnopédie No. 1 (1888) · from PDMX / MuseScore.com · CC0 1.0') "a library piece opens and shows its attribution: $credit"
    Shot '7c-library-piece' 1000
    Select-Item 'ScoreBox' $current
    Wait-Until { -not (Text 'ScoreAttribution') } 60 'the attribution to go with the piece' | Out-Null
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 30 "'$current' to load again" | Out-Null

    # 7. Tempo mode at 80%: the fake piano plays in time with one early, one late and one missed event and one wrong note.
    Select-Item 'ModeBox' 'Tempo'
    $tempoBox = Wait-Until { Find 'TempoBox' } 15 'the Tempo % box'
    $tempoBox.GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue(80)
    Wait-Until { (Text 'ProgressText') -like 'Tempo*(80% of*ready*' } 15 'tempo mode at 80%' | Out-Null
    Select-Device 'Fake piano (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'ProgressText') -like '*· playing*' } 30 'the tempo run to start after the count-in' | Out-Null
    Shot '8-tempo-playing'
    Wait-Until { (Text 'ProgressText') -like '*· finished*' } 180 'the tempo run to finish' | Out-Null
    $report = Text 'ReportText'
    Check ($report -match 'Timing\s+\d+ on time, 1 early, 1 late, 1 missed') "tempo report grades one early, one late and one missed event`n$report"
    Check ($report -match 'Wrong\s+1\b') 'tempo report counts the one wrong note'
    $clicks = if ((Text 'TempoInfo') -match '(\d+) clicks') { [int]$Matches[1] } else { 0 }
    Check ($clicks -gt 0) "the (silent) metronome clicked $clicks times"
    Shot '9-tempo-report'
    Click 'DisconnectButton'

    # 8. History (R4.4): the finished sessions (wait, computer keyboard, tempo) are saved in this run's history file; delete one, it stays deleted after a
    #    restart; Clear all empties it.
    $tempoRow = Wait-Until { (History-Items) | Where-Object { $_ -like '* · Tempo 80% · * 1 early, 1 late, 1 missed*' } } 15 'the tempo run in the history'
    Check ((History-Items).Count -eq 3) "the history lists the wait session, the computer-keyboard session and the tempo run: $tempoRow"
    Check ((Saved-History).Count -eq 3) 'all three sessions are saved in history.json'
    Show-History
    Shot '10-history'
    $row = Wait-Until {
        (Find 'HistoryList').FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))) |
            Where-Object { $_.Current.Name -eq $tempoRow } | Select-Object -First 1
    } 15 'the tempo row in the history list'
    $row.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    Click 'DeleteHistoryButton'
    Wait-Until { (History-Items).Count -eq 2 } 15 'the deleted session to leave the list' | Out-Null
    Check (@(Saved-History | Where-Object mode -eq 'Tempo').Count -eq 0 -and (Saved-History).Count -eq 2) 'deleting a session removes it from the list and the file'
    Stop-Process -Id $proc.Id
    $proc.WaitForExit()
    $proc = Start-Process -FilePath $App -PassThru
    $script:Window = Wait-Until { App-Window } 60 'the restarted app window'
    Wait-Until { (History-Items).Count } 30 'the history after a restart' | Out-Null
    $kept = History-Items
    Check ($kept.Count -eq 2 -and @($kept | Where-Object { $_ -like '* · Wait · *' }).Count -eq 2) "after a restart the history still holds the two wait sessions: $kept"
    Click 'ClearHistoryButton'
    Click 'PrimaryButton'
    Wait-Until { (Text 'HistoryStatus') -like 'No finished sessions*' } 15 'the history to be cleared' | Out-Null
    Check ((History-Items).Count -eq 0 -and (Saved-History).Count -eq 0) 'Clear all empties the list and the file'
    Check (-not (Get-ChildItem $historyDir -Filter *.partial)) 'no partial history file is left'
    Show-History
    Shot '11-history-cleared'

    # 9. Profiles and kid mode (W16).
    Click 'ParentButton'
    Answer-Gate -Wrong
    Check ([bool](Find 'GateHint')) 'a wrong answer to the parent check is refused and a new question is asked'
    Answer-Gate
    Set-Text 'ParentName' 'Mia'
    Select-Item 'ParentAvatar' '🐰'
    Select-Item 'ParentMode' 'Kid · 儿童'
    Click 'ParentAdd'
    Wait-Until { (Text 'ParentStatus') -eq 'Added Mia.' } 15 'the kid profile to be added' | Out-Null
    $saved = (Get-Content (Join-Path $historyDir 'profiles.json') -Raw | ConvertFrom-Json).profiles
    $mia = $saved | Where-Object name -eq 'Mia'
    Check ($saved.Count -eq 2 -and $mia.mode -eq 'Kid' -and $mia.dailyGoalMinutes -eq 10) 'the parent area adds a kid profile (saved, 10-minute goal)'
    Click 'CloseButton'
    Click 'ProfileButton'
    $pick = Wait-Until { Find-Name '🐰 Mia' } 15 'Mia in the profile picker'
    Wait-Until { Find 'PickerTitle' } 15 'the picker title' | Out-Null
    Shot '12-picker' 1500
    $pick.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { (Text 'KidGreeting') -like '*Mia*' } 15 'the kid home' | Out-Null
    Check ((Text 'ContinueButton') -like 'Continue: *☆*' -and (Text 'WeekStickers') -like 'This week: 0 days*') "a new kid starts on the kid home with no stars: $(Text 'ContinueButton')"
    Shot '13-kid-home' 1500
$shelves = @('ShelfLevel1', 'ShelfLevel2', 'ShelfLevel3') | Where-Object { Find $_ }
$cards = @($script:Window.FindAll('Descendants', (New-Object $PC ($AE::AutomationIdProperty, 'ShelfCard'))) | ForEach-Object { $_.Current.Name })
Check ($shelves.Count -eq 3 -and ($cards -like '茉莉花 Jasmine Flower *')) "the kid home has a shelf per level with both titles ($($cards.Count) cards; $($shelves -join ', '))"
Check (-not (Find 'LibraryButton')) 'a kid picks from the shelves, not the adult library'
    # The parent hides a level from Mia's shelves; practice is not interrupted, and the level comes back when shown again.
    Click 'KidParentButton'
    Answer-Gate
    (Wait-Until { Find 'ParentHideLevel2' } 15 'the hide-level boxes').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Click 'ParentSave'
    Wait-Until { (Text 'ParentStatus') -eq 'Saved.' } 15 'the hidden level to be saved' | Out-Null
    $miaSaved = (Get-Content (Join-Path $historyDir 'profiles.json') -Raw | ConvertFrom-Json).profiles | Where-Object name -eq 'Mia'
    Click 'ParentLock'
    Wait-Until { -not (Find 'ParentName') } 15 'the parent area to close' | Out-Null
    Check (-not (Find 'ShelfLevel2') -and (Find 'ShelfLevel1') -and (Find 'ShelfLevel3') -and "$($miaSaved.hiddenLevels)" -eq '2') "a level hidden by the parent leaves Mia's shelves (saved: $($miaSaved.hiddenLevels))"
    Click 'KidParentButton'
    Answer-Gate
    (Wait-Until { Find 'ParentHideLevel2' } 15 'the hide-level boxes').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Click 'ParentSave'
    Wait-Until { (Text 'ParentStatus') -eq 'Saved.' } 15 'the level to be shown again' | Out-Null
    Click 'ParentLock'
    Wait-Until { Find 'ShelfLevel2' } 15 'level 2 back on the shelves' | Out-Null
    Click 'KidParentButton'
    Wait-Until { Find 'GateQuestion' } 15 'the parent check for a kid' | Out-Null
    Click 'CloseButton'
    Start-Sleep -Milliseconds 800
    Check (-not (Find 'ParentName') -and -not (Find 'ImportButton')) 'in kid mode the parent area, import and piano setup stay closed without the parent check'
    Click 'KidParentButton'
    Answer-Gate
    (Wait-Until { Find 'ParentTools' } 15 'piano setup switch').GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    Click 'CloseButton'
    Click 'ContinueButton'
    Wait-Until { (Text 'ProgressText') -like '*Pass 1*' } 30 'the kid practice' | Out-Null
    Check (-not (Find 'ReportText') -and -not (Find 'ModeBox') -and -not (Find 'SectionCheck')) 'kid practice hides the report, tempo mode and section settings'
    Click 'RefreshButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Test mode*' } 15 'test-mode device list' | Out-Null
    Select-Device 'Fake piano (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'MidiActivity') -like 'Receiving:*' } 15 'notes arriving' | Out-Null
    # The kid toolbar at the CI window size (1044x780 at 100%): every target is whole, inside the window, at least 56
    # logical pixels high, and the left row ends before the profile buttons.
    $h = [IntPtr]$script:Window.Current.NativeWindowHandle
    $scale = [PcWin]::GetDpiForWindow($h) / 96.0
    [void][PcWin]::SetWindowPos($h, [IntPtr]::Zero, 0, 0, [int](1044 * $scale), [int](780 * $scale), 0x0016) # NOMOVE|NOZORDER|NOACTIVATE
    Start-Sleep -Milliseconds 1500
    $win = $script:Window.Current.BoundingRectangle
    $profileLeft = (Find 'ProfileButton').Current.BoundingRectangle.Left
    $kidTargets = 'HomeButton', 'RestartButton', 'DemoButton', 'ProfileButton', 'ParentButton', 'KidBoth', 'KidRight', 'KidLeft', 'KidSlow', 'KidMedium', 'KidFast', 'ZoomOutButton', 'ZoomResetButton', 'ZoomInButton'
    foreach ($id in $kidTargets + 'ImportButton', 'DeleteScoreButton') {
        $e = Find $id
        Check ([bool]$e) "kid toolbar: $id is shown"
        $b = $e.Current.BoundingRectangle
        $inside = -not $e.Current.IsOffscreen -and $b.Left -ge $win.Left -and $b.Right -le $win.Right -and $b.Top -ge $win.Top -and $b.Bottom -le $win.Bottom
        $clear = $id -in 'ProfileButton', 'ParentButton' -or $id -like 'Kid*' -or $id -like 'Zoom*' -or $b.Right -le $profileLeft
        $tall = $id -notin $kidTargets -or $b.Height -ge 56 * $scale - 1
        Check ($inside -and $clear -and $tall) "kid toolbar at 1044x780: $id is whole and in the window$(if ($id -in $kidTargets) { ', 56 px high' }) ($([int]($b.Width / $scale))x$([int]($b.Height / $scale)) at $([int](($b.Left - $win.Left) / $scale)),$([int](($b.Top - $win.Top) / $scale)))"
    }
    Shot '14-kid-practice'
    $stars = Wait-Until { $t = Text 'ResultStars'; if ($t -like '* of 3 stars') { $t } } 180 'the star result'
    # The history is written in the background after the result shows.
    $kidSaved = @(Wait-Until { $k = @(Saved-History $mia.id); if ($k.Count -ge 1) { ,$k } } 15 "Mia's saved session")
    Check ($kidSaved.Count -eq 1 -and $kidSaved[0].goal -eq 1 -and $kidSaved[0].wrongNotes -eq 1) "after one clean pass the kid gets $stars; the session (goal 1, one wrong note) is in Mia's history"
    Check ((Text 'LastResultText') -notmatch 'Wrong') "kid feedback never says wrong: $(Text 'LastResultText')"
    Shot '15-kid-result'
    Click 'ResultHome'
    Wait-Until { (Text 'ContinueButton') -like 'Continue: *★*' } 15 'the stars on the kid home' | Out-Null
    Check ((Text 'WeekStickers') -like 'This week: 1 day*' -and (Text 'StreakText') -like '*1-day streak*') "the kid home shows today's sticker and streak: $(Text 'ContinueButton')"
    # The computer keyboard in kid practice at 1044x780: the whole key map is drawn inside the window (its last words have
    # glyph rectangles, not just an element with the full name).
    Click 'ContinueButton'
    Wait-Until { (Text 'ProgressText') -like '*Pass 1*' } 30 'the kid practice again' | Out-Null
    Select-Device 'Computer keyboard (QWERTY)'
    Click 'ConnectButton'
    $map = Wait-Until { $t = Text 'KidKeyMap'; if ($t -like '*octave down/up') { $t } } 15 'the kid key map'
    Start-Sleep -Milliseconds 800
    $win = $script:Window.Current.BoundingRectangle
    # The text element can be re-created while it is read (a stale element throws): read it again until it answers.
    # WinUI's TextBlock text pattern has no FindText, so take the document's last seven characters ('down/up').
    $glyphs = Wait-Until {
        $doc = (Find 'KidKeyMap').GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern).DocumentRange
        $tail = $doc.Clone()
        $tail.MoveEndpointByRange([System.Windows.Automation.Text.TextPatternRangeEndpoint]::Start, $doc, [System.Windows.Automation.Text.TextPatternRangeEndpoint]::End)
        [void]$tail.MoveEndpointByUnit([System.Windows.Automation.Text.TextPatternRangeEndpoint]::Start, [System.Windows.Automation.Text.TextUnit]::Character, -7)
        if ($tail.GetText(-1) -eq 'down/up') { [pscustomobject]@{ Rects = @($tail.GetBoundingRectangles()); All = @($doc.GetBoundingRectangles()) } }
    } 15 'the kid key map text'
    $rects = $glyphs.Rects
    $out = @(@($rects) + @($glyphs.All) | Where-Object { $_.Width -le 0 -or $_.Left -lt $win.Left -or $_.Right -gt $win.Right -or $_.Bottom -gt $win.Bottom })
    $drawn = $rects.Count -gt 0 -and $out.Count -eq 0
    Check $drawn "kid key map at 1044x780 is drawn to its end inside the window: $map ($($rects.Count) glyph boxes for 'down/up', $($glyphs.All.Count) lines)"
    Shot '15b-kid-computer-keyboard'
    Click 'DisconnectButton'
    Click 'HomeButton'
    Wait-Until { Find 'KidSwitchButton' } 15 'the kid home again' | Out-Null
    Click 'KidSwitchButton'
    (Wait-Until { Find-Name '🙂 Me' } 15 'Me in the picker').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { (Text 'HistoryStatus') -like 'No finished sessions*' } 15 'the adult history' | Out-Null
    Check ((History-Items).Count -eq 0 -and (Saved-History).Count -eq 0) "switching to the adult profile shows none of the kid's sessions"
    Check ([bool](Find 'ImportButton') -and [bool](Find 'ReportText')) 'the adult profile has the full layout back'

    # W18: behind the parent check, a parent sees each profile's practice: Mia's session and stars, none for Me.
    Click 'ParentButton'
    $first = Wait-Until { if (Find 'ParentProfiles') { 'open' } elseif (Find 'GateQuestion') { 'gate' } } 15 'the parent check or area'
    if ($first -eq 'gate') { Answer-Gate }
    Select-Item 'ParentProfiles' '🐰 Mia (kid)'
    $progress = Wait-Until { $t = Text 'ParentProgress'; if ($t -like '🐰 Mia: 1 session*') { $t } } 15 "Mia's progress"
    Check ($progress -match '★ [1-3] in total' -and $progress -like '*Songs (best stars)*★*' -and $progress -like '*Latest 1 session*') "the parent area shows Mia's sessions and stars: $progress"
    Shot '15c-parent-progress'
    Select-Item 'ParentProfiles' '🙂 Me (adult)'
    Wait-Until { (Text 'ParentProgress') -eq '🙂 Me has no finished sessions yet.' } 15 "Me's empty progress" | Out-Null
    Check $true "the parent area shows each profile's own practice (Me: none)"
    # M0 #46 R1: an inactive profile's malformed history is set aside, and the parent is told so instead of "no sessions".
    $miaFile = Join-Path $historyDir "history-$($mia.id).json"
    $miaGood = Get-Content $miaFile -Raw
    Set-Content $miaFile '{"version":1,"entries":[{"id":"broken"}]}' -NoNewline
    Select-Item 'ParentProfiles' '🐰 Mia (kid)'
    $warn = Wait-Until { $t = Text 'ParentProgress'; if ($t -like '⚠ Mia*could not be read*') { $t } } 15 "Mia's set-aside notice"
    Check ($warn -like '*history-*.json.unreadable*' -and (Test-Path "$miaFile.unreadable")) "the parent area reports a set-aside history: $($warn.Split([char]10)[0])"
    Select-Item 'ParentProfiles' '🙂 Me (adult)'
    Wait-Until { (Text 'ParentProgress') -eq '🙂 Me has no finished sessions yet.' } 15 "Me again" | Out-Null
    Select-Item 'ParentProfiles' '🐰 Mia (kid)'
    Wait-Until { (Text 'ParentProgress') -like '⚠ Mia*' } 15 "the notice on a second look" | Out-Null
    Check $true 'the set-aside notice stays while the parent area is open'
    Set-Content $miaFile $miaGood -NoNewline
    Remove-Item "$miaFile.unreadable"
    Click 'CloseButton'

    # M0 #55: a stopped practice (one completed pass, goal not reached) whose save fails is never lost silently. Me's history
    # file is replaced by a folder, so every write to it fails.
    $meFile = Join-Path $historyDir 'history-default.json'
    function Stop-After-One-Pass([string]$What) {
        (Find 'GoalBox').GetCurrentPattern([System.Windows.Automation.RangeValuePattern]::Pattern).SetValue(3)
        Select-Device 'Fake piano (test)'
        Click 'ConnectButton'
        $started = Get-Date
        Wait-Until { (Text 'ProgressText') -like '*Pass 2*' } 180 "a completed pass ($What)" | Out-Null
        Click 'DisconnectButton'
        return (Get-Date) - $started
    }
    Stop-After-One-Pass 'before a profile switch' | Out-Null
    Remove-Item $meFile -ErrorAction SilentlyContinue
    New-Item -ItemType Directory $meFile | Out-Null
    Click 'ProfileButton'
    (Wait-Until { Find-Name '🐰 Mia' } 15 'Mia in the picker').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { Find-Name 'Me: Could not save this session to the history' } 30 "the failed save of Me's practice after switching to Mia" | Out-Null
    Check $true "switching profiles reports the old profile's failed save by its name"
    Click 'KidSwitchButton'
    (Wait-Until { Find-Name '🙂 Me' } 15 'Me in the picker').GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { [bool](Find 'ImportButton') } 15 'the adult layout' | Out-Null
    # M0 #66: the practice is left by Restart (its save fails in the background) and the new one has no pass to save;
    # closing must still wait for the earlier saves (this one and the one from the switch) and ask.
    $onePass = @(Stop-After-One-Pass 'before a restart')[-1]
    Click 'RestartButton'
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 15 'the restarted practice' | Out-Null
    # M0 #71: the fake piano keeps playing the new practice while the window waits to close; closing ended that practice
    # (no pass yet), so the pass the piano completes meanwhile is not practice to save.
    Select-Device 'Fake piano (test)'
    Click 'ConnectButton'
    $script:Window.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close()
    Wait-Until { Find-Name 'Practice not saved' } 15 'the Practice not saved dialog on close' | Out-Null
    Check (-not $proc.HasExited -and [bool](Find-Name 'Close anyway')) 'closing with a practice left unsaved by a restart keeps the window and offers Retry or Close anyway'
    Start-Sleep -Seconds ([int]$onePass.TotalSeconds + 5) # the fake piano would complete a pass by now
    Remove-Item $meFile
    Click 'PrimaryButton'
    Check ($proc.WaitForExit(15000)) 'after Retry succeeds the window closes'
    $kept = Saved-History
    Check ($kept.Count -eq 2 -and -not ($kept | Where-Object goalReached)) "Retry saved both left practices (switch and restart) and nothing played after closing ($($kept.Count) entries)"

    # Dark theme (test-only override): with two profiles the app starts on the picker; the kid home and practice follow.
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id }
    $proc.WaitForExit()
    $env:PIANOCOACH_THEME = 'Dark'
    $proc = Start-Process -FilePath $App -PassThru
    $script:Window = Wait-Until { App-Window } 60 'the dark app window'
    $pick = Wait-Until { Find-Name '🐰 Mia' } 30 'the picker on start with two profiles'
    Wait-Until { Find 'PickerTitle' } 15 'the picker title' | Out-Null
    Check $true 'with more than one profile the app starts on the profile picker'
    Shot '16-dark-picker' 2500
    $pick.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
    Wait-Until { (Text 'ContinueButton') -like 'Continue: *★*' } 15 "Mia's kid home after a restart" | Out-Null
    Shot '17-dark-kid-home' 1500
    Click 'ContinueButton'
    Wait-Until { (Text 'ProgressText') -like '*Pass 1*' -and -not (Find 'KidGreeting') -and (Find 'KidBoth') } 30 'the dark kid practice' | Out-Null
    Shot '18-dark-kid-practice' 1500
    Write-Host 'Fake piano end-to-end: all checks passed.'
}
catch {
    if ($script:Window) { try { Shot 'failure' } catch { } }
    throw
}
finally {
    Remove-Item Env:PIANOCOACH_THEME -ErrorAction SilentlyContinue
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id }
    Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}
