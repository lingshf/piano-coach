using PianoCoach.Input;

namespace PianoCoach.Playback;

/// <summary>
/// The demo on the connected piano (MIDI note-on/note-off on channel 1). At the end of a run it releases every note it
/// switched on and sends All Notes Off (CC123).
/// </summary>
public sealed class PianoDemoOutput(PianoOut piano) : IDemoOutput
{
    public void NoteOn(int pitch) => piano.Send([0x90, (byte)pitch, 90]);

    public void NoteOff(int pitch) => piano.Send([0x80, (byte)pitch, 0]);

    public void AllNotesOff() => piano.ReleaseAll();
}

/// <summary>A demo sink that makes no sound (fake-piano test mode); counts what it was asked to play.</summary>
public sealed class SilentDemoOutput : IDemoOutput
{
    private int _messages;

    public int Messages => Volatile.Read(ref _messages);

    public void NoteOn(int pitch) => Interlocked.Increment(ref _messages);

    public void NoteOff(int pitch) => Interlocked.Increment(ref _messages);
}
