using System.Diagnostics;
using Microsoft.UI.Dispatching;
using PianoCoach.Playback;
using Windows.Devices.Midi;

namespace PianoCoach.App;

/// <summary>
/// Playback context, Windows side: plays a <see cref="DemoPlan"/> on the built-in GS synthesizer (MidiSynthesizer)
/// from a background thread. Raises actions on the UI thread for highlighting; never touches practice state.
/// </summary>
public sealed class DemoPlayer(DispatcherQueue ui) : IDisposable
{
    private readonly object _gate = new();
    private MidiSynthesizer? _synth;
    private Task<MidiSynthesizer?>? _synthTask;
    private CancellationTokenSource? _run;

    /// <summary>Opening the GS synth takes seconds; start it early so the first demo starts promptly.</summary>
    public void WarmUp() => _synthTask ??= Task.Run(async () => (MidiSynthesizer?)await MidiSynthesizer.CreateAsync());

    public event Action<DemoAction>? ActionPlayed;
    public event Action? Stopped;

    /// <summary>True from <see cref="StartAsync"/> until <see cref="Stopped"/> is raised. UI thread only.</summary>
    public bool Playing => _run is not null;

    public async Task StartAsync(DemoPlan plan)
    {
        Stop();
        WarmUp();
        _synth ??= await _synthTask!
            ?? throw new InvalidOperationException("The Windows MIDI synthesizer is not available.");
        var run = new CancellationTokenSource();
        _run = run;
        var synth = _synth;
        new Thread(() => Play(plan, synth, run)) { IsBackground = true, Name = "Demo playback", Priority = ThreadPriority.AboveNormal }.Start();
    }

    private void Play(DemoPlan plan, MidiSynthesizer synth, CancellationTokenSource run)
    {
        var sounding = new HashSet<int>();
        var clock = Stopwatch.StartNew();
        try
        {
            while (!run.IsCancellationRequested && !plan.Done)
            {
                foreach (var action in plan.Due(clock.Elapsed.TotalMilliseconds))
                {
                    lock (_gate)
                    {
                        if (run.IsCancellationRequested || _synth != synth) break;
                        if (action.Kind == DemoActionKind.NoteOn && sounding.Add(action.Pitch))
                            synth.SendMessage(new MidiNoteOnMessage(0, (byte)action.Pitch, 90));
                        else if (action.Kind == DemoActionKind.NoteOff && sounding.Remove(action.Pitch))
                            synth.SendMessage(new MidiNoteOffMessage(0, (byte)action.Pitch, 0));
                    }
                    ui.TryEnqueue(() => { if (_run == run) ActionPlayed?.Invoke(action); });
                }
                Thread.Sleep(2);
            }
        }
        finally
        {
            lock (_gate)
                if (_synth == synth)
                    foreach (var pitch in sounding) synth.SendMessage(new MidiNoteOffMessage(0, (byte)pitch, 0));
            ui.TryEnqueue(() => Finish(run));
        }
    }

    /// <summary>Stops playback; <see cref="Stopped"/> follows once the notes are released.</summary>
    public void Stop()
    {
        if (_run is not { } run) return;
        run.Cancel();
        Finish(run);
    }

    private void Finish(CancellationTokenSource run)
    {
        if (_run != run) return;
        _run = null;
        Stopped?.Invoke();
    }

    public void Dispose()
    {
        _run?.Cancel();
        _run = null;
        lock (_gate)
        {
            _synth?.Dispose();
            _synth = null;
        }
    }
}

