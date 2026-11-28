using PianoCoach.Input;

namespace PianoCoach.Playback;

/// <summary>Sends demo notes to <paramref name="main"/> and, while one is connected, also to the piano <paramref name="mirror"/> returns.</summary>
public sealed class MirroredDemoOutput(IDemoOutput main, Func<IDemoOutput?> mirror) : IDemoOutput, IDisposable
{
    public void NoteOn(int pitch)
    {
        main.NoteOn(pitch);
        mirror()?.NoteOn(pitch);
    }

    public void NoteOff(int pitch)
    {
        main.NoteOff(pitch);
        mirror()?.NoteOff(pitch);
    }

    public void Dispose() => (main as IDisposable)?.Dispose();
}

/// <summary>Demo-out to a <see cref="FakePiano"/>, as MIDI 1.0 note-on/note-off on channel 1.</summary>
public sealed class FakePianoDemoOutput(FakePiano piano) : IDemoOutput
{
    public void NoteOn(int pitch) => piano.Receive([0x90, (byte)pitch, 90]);

    public void NoteOff(int pitch) => piano.Receive([0x80, (byte)pitch, 0]);
}

/// <summary>A demo sink that makes no sound (fake-piano test mode); counts what it was asked to play.</summary>
public sealed class SilentDemoOutput : IDemoOutput
{
    private int _messages;

    public int Messages => Volatile.Read(ref _messages);

    public void NoteOn(int pitch) => Interlocked.Increment(ref _messages);

    public void NoteOff(int pitch) => Interlocked.Increment(ref _messages);
}
