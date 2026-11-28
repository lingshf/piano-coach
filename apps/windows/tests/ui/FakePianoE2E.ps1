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
using System; using System.Runtime.InteropServices;
public static class PcWin {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  public struct RECT { public int L, T, R, B; }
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
function Find([string]$Id) { $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::AutomationIdProperty, $Id))) }
function Text([string]$Id) { try { $e = Find $Id; if ($e) { $e.Current.Name } else { '' } } catch { '' } }
function Click([string]$Id) {
    $e = Wait-Until { Find $Id } 15 "button $Id"
    Wait-Until { $e.Current.IsEnabled } 15 "$Id enabled" | Out-Null
    $e.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}
function Select-Device([string]$Name) {
    $box = Find 'DeviceBox'
    $expand = $box.GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern)
    $expand.Expand()
    $item = Wait-Until {
        $box.FindAll('Descendants', (New-Object $PC ($AE::ControlTypeProperty, [System.Windows.Automation.ControlType]::ListItem))) |
            Where-Object { $_.Current.Name -eq $Name } | Select-Object -First 1
    } 10 "device '$Name' in the list"
    $item.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    $expand.Collapse()
    Start-Sleep -Milliseconds 800
}
function Shot([string]$Name) {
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

$env:PIANOCOACH_FAKE_PIANO = '1'
$proc = Start-Process -FilePath $App -PassThru
try {
    $script:Window = Wait-Until {
        $AE::RootElement.FindFirst('Children', (New-Object $PC ($AE::ProcessIdProperty, $proc.Id)))
    } 60 'the app window'
    Wait-Until { (Text 'ProgressText') -like 'Pass 1*' } 60 'the default score to load' | Out-Null

    # 1. Test mode lists only fake pianos.
    Click 'RefreshButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Test mode*' } 15 'test-mode device list' | Out-Null
    Check $true 'Find devices lists fake pianos only, without a USB/Bluetooth scan'

    # 2. Practice with a wrong note until the goal is reached.
    Select-Device 'Fake piano (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -eq 'Connected: Fake piano (test)' } 15 'connected' | Out-Null
    Wait-Until { (Text 'MidiActivity') -like 'Receiving:*' } 15 'notes arriving' | Out-Null
    Shot '1-practising'
    Wait-Until { (Text 'ProgressText') -like 'Finished*' } 180 'the goal to be reached' | Out-Null
    $report = Text 'ReportText'
    Check ($report -match 'goal reached') 'report shows the goal reached'
    Check ($report -match 'pass 1: 1 wrong note') 'report shows the wrong note in pass 1'
    Check ($report -match 'Wrong\s+1\b') 'exactly one wrong note'
    Shot '2-goal-reached'

    # 3. Demo-out to the fake piano (silent synth in test mode).
    Click 'DemoButton'
    $out = Wait-Until { $t = Text 'MidiActivity'; if ($t -match 'fake piano received (\d+) MIDI') { [int]$Matches[1] } } 180 'the demo to finish'
    Check ($out -gt 0 -and $out % 2 -eq 0) "demo-out: the fake piano received $out messages (note-on/off pairs)"
    Shot '3-demo-out'

    # 4. A dropped connection is reported.
    Select-Device 'Fake piano, drops after playing (test)'
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Lost connection to Fake piano, drops after playing*' } 180 'the lost device' | Out-Null
    $notice = Wait-Until { $script:Window.FindFirst('Descendants', (New-Object $PC ($AE::NameProperty, 'Piano disconnected'))) } 10 'the Piano disconnected notice'
    Check ($null -ne $notice) 'Piano disconnected notice shown'
    Shot '4-lost'

    # 5. Reconnect.
    Click 'ConnectButton'
    Wait-Until { (Text 'DeviceStatus') -like 'Connected: Fake piano, drops after playing*' } 15 'reconnected' | Out-Null
    Check $true 'reconnect after the loss'
    Shot '5-reconnected'
    Write-Host 'Fake piano end-to-end: all checks passed.'
}
catch {
    if ($script:Window) { try { Shot 'failure' } catch { } }
    throw
}
finally {
    if (-not $proc.HasExited) { Stop-Process -Id $proc.Id }
}
