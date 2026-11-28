using System.Diagnostics;

namespace PianoCoach.Playback;

/// <summary>Where demo notes sound (the Windows GS synth in the app, a fake in tests).</summary>
public interface IDemoOutput
{
    void NoteOn(int pitch);
    void NoteOff(int pitch);
}

/// <summary>
/// Plays a <see cref="DemoPlan"/> on a background thread. Never touches practice state.
/// <para>Lifetime rules: <see cref="Active"/> is true from <see cref="StartAsync"/> (including the wait for the output)
/// until <see cref="Stopped"/> is raised. <see cref="Stop"/> cancels a pending start too. A run only starts after the
/// previous run released its notes, and <see cref="Stopped"/> is raised only after that release.</para>
/// <para><paramref name="post"/> marshals <see cref="ActionPlayed"/> and <see cref="Stopped"/> to the consumer
/// (the UI thread); actions from a stopped or replaced run are never delivered.</para>
/// </summary>
public sealed class DemoPlayer(Func<Task<IDemoOutput>> openOutput, Action<Action> post) : IDisposable
{
    private readonly object _lock = new();
    private Task<IDemoOutput>? _output;
    private Run? _run;
    private Task _lastRunDone = Task.CompletedTask;
    private int _revision;
    private bool _active;
    private bool _disposed;

    public event Action<DemoAction>? ActionPlayed;
    public event Action? Stopped;

    public bool Active
    {
        get
        {
            lock (_lock)
            {
                return _active;
            }
        }
    }

    /// <summary>Opening the output can take seconds; start it early so the first demo starts promptly.</summary>
    public Task WarmUp() => Output();

    private Task<IDemoOutput> Output()
    {
        lock (_lock)
        {
            return _output ??= Task.Run(openOutput);
        }
    }

    /// <summary>Returns false if the start was cancelled or replaced while waiting.</summary>
    public async Task<bool> StartAsync(DemoPlan plan)
    {
        int revision;
        Task previous;
        lock (_lock)
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            revision = ++_revision;
            _active = true;
            previous = CancelRun();
        }
        await previous.ConfigureAwait(false);
        IDemoOutput output;
        try
        {
            output = await Output().ConfigureAwait(false);
        }
        catch
        {
            lock (_lock)
            {
                _output = null;
            }
            post(() => Finish(revision));
            throw;
        }
        lock (_lock)
        {
            if (revision != _revision || _disposed)
            {
                return false;
            }
            _run = new Run(revision);
            _lastRunDone = _run.Done.Task;
            var run = _run;
            new Thread(() => Play(plan, output, run)) { IsBackground = true, Name = "Demo playback", Priority = ThreadPriority.AboveNormal }.Start();
            return true;
        }
    }

    /// <summary>Stops playback or a pending start; <see cref="Stopped"/> follows once the notes are released.</summary>
    public void Stop()
    {
        int revision;
        Task previous;
        lock (_lock)
        {
            if (!_active || _disposed)
            {
                return;
            }
            revision = ++_revision;
            previous = CancelRun();
        }
        previous.ContinueWith(_ => post(() => Finish(revision)), TaskScheduler.Default);
    }

    /// <summary>Cancels the current run; returns when the last started run has released its notes.</summary>
    private Task CancelRun()
    {
        if (_run is { } run)
        {
            _run = null;
            run.Cancel.Cancel();
        }
        return _lastRunDone;
    }

    private void Play(DemoPlan plan, IDemoOutput output, Run run)
    {
        var sounding = new HashSet<int>();
        var clock = Stopwatch.StartNew();
        try
        {
            while (!run.Cancel.IsCancellationRequested && !plan.Done)
            {
                foreach (var action in plan.Due(clock.Elapsed.TotalMilliseconds))
                {
                    if (run.Cancel.IsCancellationRequested)
                    {
                        break;
                    }
                    if (action.Kind == DemoActionKind.NoteOn && sounding.Add(action.Pitch))
                    {
                        output.NoteOn(action.Pitch);
                    }
                    else if (action.Kind == DemoActionKind.NoteOff && sounding.Remove(action.Pitch))
                    {
                        output.NoteOff(action.Pitch);
                    }
                    post(() => Deliver(run.Revision, action));
                }
                Thread.Sleep(2);
            }
        }
        finally
        {
            foreach (var pitch in sounding)
            {
                output.NoteOff(pitch);
            }
            run.Done.SetResult();
            post(() => Finish(run.Revision));
        }
    }

    private bool IsCurrent(int revision)
    {
        lock (_lock)
        {
            return revision == _revision && !_disposed;
        }
    }

    private void Deliver(int revision, DemoAction action)
    {
        if (IsCurrent(revision))
        {
            ActionPlayed?.Invoke(action);
        }
    }

    private void Finish(int revision)
    {
        lock (_lock)
        {
            if (revision != _revision || !_active || _disposed)
            {
                return;
            }
            _active = false;
            _run = null;
        }
        Stopped?.Invoke();
    }

    /// <summary>Stops any run; the output is disposed after the run released its notes.</summary>
    public void Dispose()
    {
        Task previous;
        Task<IDemoOutput>? output;
        lock (_lock)
        {
            if (_disposed)
            {
                return;
            }
            _disposed = true;
            _active = false;
            ++_revision;
            previous = CancelRun();
            output = _output;
        }
        if (output is not null)
        {
            Task.WhenAll(previous, output).ContinueWith(_ =>
            {
                if (output.IsCompletedSuccessfully && output.Result is IDisposable d)
                {
                    d.Dispose();
                }
            }, TaskScheduler.Default);
        }
    }

    private sealed class Run(int revision)
    {
        public int Revision { get; } = revision;
        public CancellationTokenSource Cancel { get; } = new();
        public TaskCompletionSource Done { get; } = new(TaskCreationOptions.RunContinuationsAsynchronously);
    }
}
