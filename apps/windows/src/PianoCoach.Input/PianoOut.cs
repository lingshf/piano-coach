using System.Runtime.InteropServices;

namespace PianoCoach.Input;

/// <summary>
/// MIDI 1.0 out to the connected piano (one per connection). It remembers which notes it switched on, so
/// <see cref="ReleaseAll"/> and closing can release each of them and then send All Notes Off (CC123): a stopped demo,
/// a disconnect, a switch to another device or closing the app never leaves a note sounding on the piano. After
/// <see cref="Dispose"/> (the connection was closed or lost) every send is ignored. Thread-safe; messages go out in order.
/// </summary>
public abstract class PianoOut : IDisposable
{
    /// <summary>All Notes Off (control change 123) on channel 1.</summary>
    public static IReadOnlyList<byte> AllNotesOff { get; } = [0xB0, 123, 0];

    private readonly object _lock = new();
    private readonly SortedSet<(int Channel, int Pitch)> _held = [];
    private bool _closed;

    /// <summary>Sends one MIDI 1.0 message; ignored once closed.</summary>
    public void Send(byte[] message)
    {
        ArgumentNullException.ThrowIfNull(message);
        lock (_lock)
        {
            if (_closed)
            {
                return;
            }

            // Tracked first: if the write fails half-way the note may still sound, so it is released later.
            Track(message);
            Write(message);
        }
    }

    /// <summary>Releases every note this output switched on, then sends All Notes Off.</summary>
    public void ReleaseAll()
    {
        lock (_lock)
        {
            if (!_closed)
            {
                Silence(bestEffort: false);
            }
        }
    }

    /// <summary>Releases held notes and sends All Notes Off (best effort: the device may already be gone), then frees the device.</summary>
    public void Dispose()
    {
        lock (_lock)
        {
            if (_closed)
            {
                return;
            }

            Silence(bestEffort: true);
            _closed = true;
        }

        Release();
        GC.SuppressFinalize(this);
    }

    /// <summary>Writes one message to the device, in order with the earlier ones.</summary>
    protected abstract void Write(byte[] message);

    /// <summary>Frees the device once the last message (All Notes Off) was handed over.</summary>
    protected virtual void Release()
    {
    }

    private void Silence(bool bestEffort)
    {
        var held = _held.ToList();
        _held.Clear();
        foreach (var (channel, pitch) in held)
        {
            WriteOrSkip([(byte)(0x80 | channel), (byte)pitch, 0], bestEffort);
        }

        WriteOrSkip([.. AllNotesOff], bestEffort);
    }

    private void WriteOrSkip(byte[] message, bool bestEffort)
    {
        try
        {
            Write(message);
        }
        catch (Exception e) when (bestEffort && e is IOException or InvalidOperationException or ObjectDisposedException
            or COMException or UnauthorizedAccessException)
        {
        }
    }

    private void Track(byte[] message)
    {
        if (message.Length < 3)
        {
            return;
        }

        var kind = message[0] & 0xF0;
        var key = (message[0] & 0x0F, message[1] & 0x7F);
        if (kind == 0x90 && message[2] > 0)
        {
            _held.Add(key);
        }
        else if (kind == 0x80 || kind == 0x90)
        {
            _held.Remove(key);
        }
        else if (kind == 0xB0 && message[1] is 123 or 120)
        {
            _held.RemoveWhere(h => h.Channel == key.Item1);
        }
    }
}

/// <summary>MIDI out to a <see cref="FakePiano"/>: everything sent is recorded in <see cref="FakePiano.Received"/>.</summary>
public sealed class FakePianoOut(FakePiano piano) : PianoOut
{
    protected override void Write(byte[] message) => piano.Receive(message);
}
