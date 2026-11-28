namespace PianoCoach.Input;

public enum FakeStepKind { NoteOn, NoteOff, Lose }

/// <summary>One scripted action of a <see cref="FakePiano"/>, done <paramref name="DelayMs"/> after the previous one.</summary>
public readonly record struct FakeStep(int DelayMs, FakeStepKind Kind, int Pitch = 0, int Velocity = 0);

/// <summary>
/// A simulated piano for tests and demos without hardware. It plays a script as raw MIDI 1.0 bytes (the same bytes a
/// USB or BLE piano delivers, so they go through <see cref="MidiParser"/>), can drop its connection, and records every
/// message the app sends to it. Thread-safe.
/// </summary>
public sealed class FakePiano(IReadOnlyList<FakeStep> script, Func<int, CancellationToken, Task>? delay = null)
{
    private readonly Func<int, CancellationToken, Task> _delay = delay ?? ((ms, token) => Task.Delay(ms, token));
    private readonly List<byte[]> _received = [];

    /// <summary>A MIDI message from the piano to the app.</summary>
    public event Action<byte[]>? MessageSent;

    /// <summary>The piano dropped the connection (a <see cref="FakeStepKind.Lose"/> step).</summary>
    public event Action? ConnectionLost;

    /// <summary>Messages the app sent to the piano, in order.</summary>
    public IReadOnlyList<byte[]> Received
    {
        get
        {
            lock (_received)
            {
                return [.. _received];
            }
        }
    }

    /// <summary>Plays the script until it ends, the piano is lost, or <paramref name="token"/> is cancelled.</summary>
    public async Task PlayAsync(CancellationToken token)
    {
        foreach (var step in script)
        {
            if (step.DelayMs > 0)
            {
                await _delay(step.DelayMs, token).ConfigureAwait(false);
            }

            token.ThrowIfCancellationRequested();
            switch (step.Kind)
            {
                case FakeStepKind.NoteOn:
                    MessageSent?.Invoke([0x90, (byte)step.Pitch, (byte)step.Velocity]);
                    break;
                case FakeStepKind.NoteOff:
                    MessageSent?.Invoke([0x80, (byte)step.Pitch, 0]);
                    break;
                default:
                    ConnectionLost?.Invoke();
                    return;
            }
        }
    }

    /// <summary>The app sends a MIDI message to the piano (demo-out).</summary>
    public void Receive(ReadOnlySpan<byte> message)
    {
        lock (_received)
        {
            _received.Add(message.ToArray());
        }
    }

    /// <summary>
    /// A script that plays <paramref name="events"/> (each a chord of pitches) <paramref name="passes"/> times. In the
    /// first pass, before event <paramref name="wrongAtEvent"/>, it plays the wrong pitch <paramref name="wrongPitch"/>.
    /// Chord notes are pressed in reverse order. With <paramref name="loseAtEnd"/> the piano drops the connection afterwards.
    /// </summary>
    public static IReadOnlyList<FakeStep> PlayThrough(
        IReadOnlyList<IReadOnlyList<int>> events, int passes, int? wrongAtEvent = null, int wrongPitch = 61, bool loseAtEnd = false, int gapMs = 350)
    {
        ArgumentNullException.ThrowIfNull(events);
        var steps = new List<FakeStep>();
        var wait = 1000;
        void Add(FakeStepKind kind, int pitch = 0, int velocity = 0)
        {
            steps.Add(new(wait, kind, pitch, velocity));
            wait = 0;
        }

        for (var pass = 1; pass <= passes; pass++)
        {
            for (var i = 0; i < events.Count; i++)
            {
                if (pass == 1 && i == wrongAtEvent)
                {
                    wait += gapMs;
                    Add(FakeStepKind.NoteOn, wrongPitch, 70);
                    wait = gapMs / 2;
                    Add(FakeStepKind.NoteOff, wrongPitch);
                }

                var chord = events[i];
                wait += gapMs;
                for (var n = chord.Count - 1; n >= 0; n--)
                {
                    Add(FakeStepKind.NoteOn, chord[n], 80);
                    wait = 20;
                }

                wait = gapMs / 2;
                foreach (var pitch in chord)
                {
                    Add(FakeStepKind.NoteOff, pitch);
                }
            }
        }

        if (loseAtEnd)
        {
            wait += gapMs;
            Add(FakeStepKind.Lose);
        }

        return steps;
    }
}
