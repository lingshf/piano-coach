namespace PianoCoach.Input;

/// <summary>
/// A <see cref="FakePiano"/> as one connection of <see cref="InputConnections{TDevice, TLink}"/>: its MIDI goes to the
/// attempt, its drop reports the attempt lost. Disposing stops the script and unhooks the piano.
/// </summary>
public sealed class FakePianoLink : IDisposable
{
    private readonly CancellationTokenSource _stop = new();
    private readonly Action<byte[]> _message;
    private readonly Action _lost;
    private int _disposed;

    public FakePianoLink(FakePiano piano, InputAttempt attempt)
    {
        ArgumentNullException.ThrowIfNull(piano);
        ArgumentNullException.ThrowIfNull(attempt);
        Piano = piano;
        Attempt = attempt;
        _message = attempt.Emit;
        _lost = attempt.Lost;
        piano.MessageSent += _message;
        piano.ConnectionLost += _lost;
        Out = new FakePianoOut(piano);
    }

    public FakePiano Piano { get; }

    /// <summary>MIDI out to the fake piano; closed (held notes released, All Notes Off) when the link is disposed.</summary>
    public PianoOut Out { get; }

    /// <summary>The connection's callbacks; tests keep it to deliver a late callback after a reconnect.</summary>
    public InputAttempt Attempt { get; }

    /// <summary>Plays the piano's script in the background; ends when the script ends or the link is disposed.</summary>
    public Task Start()
    {
        var token = _stop.Token;
        return Task.Run(async () =>
        {
            try
            {
                await Piano.PlayAsync(token).ConfigureAwait(false);
            }
            catch (OperationCanceledException)
            {
            }
        }, CancellationToken.None);
    }

    public void Dispose()
    {
        if (Interlocked.Exchange(ref _disposed, 1) == 1)
        {
            return;
        }
        Out.Dispose();
        Piano.MessageSent -= _message;
        Piano.ConnectionLost -= _lost;
        _stop.Cancel();
        _stop.Dispose();
    }
}
