using PianoCoach.Input;
using PianoCoach.Practice;

namespace PianoCoach.Tests;

/// <summary>The computer keyboard as a piano (W17): key map, octave shift, fixed velocity, and the shared MIDI input path.</summary>
public class ComputerKeyboardTests
{
    private readonly List<byte[]> _sent = [];

    private ComputerKeyboard Keys() => new(_sent.Add);

    [Theory]
    [InlineData('A', 60)]
    [InlineData('W', 61)]
    [InlineData('S', 62)]
    [InlineData('E', 63)]
    [InlineData('D', 64)]
    [InlineData('F', 65)]
    [InlineData('T', 66)]
    [InlineData('G', 67)]
    [InlineData('Y', 68)]
    [InlineData('H', 69)]
    [InlineData('U', 70)]
    [InlineData('J', 71)]
    [InlineData('K', 72)]
    public void EachNoteKeyPlaysItsPitchAtTheFixedVelocity(char key, int pitch)
    {
        var keys = Keys();
        Assert.True(keys.KeyDown(key));
        Assert.True(keys.KeyUp(key));
        Assert.Equal([[0x90, (byte)pitch, ComputerKeyboard.Velocity], [0x80, (byte)pitch, 0]], _sent);
        Assert.Equal(key, keys.Labels[pitch]);
    }

    [Fact]
    public void OtherKeysAreNotUsed()
    {
        var keys = Keys();
        foreach (var key in "BCILMNOPQRV1 ")
        {
            Assert.False(keys.KeyDown(key));
            Assert.False(keys.KeyUp(key));
        }

        Assert.Empty(_sent);
    }

    [Fact]
    public void AHeldKeyDoesNotRepeat()
    {
        var keys = Keys();
        keys.KeyDown('A');
        Assert.True(keys.KeyDown('A'));
        keys.KeyDown('A');
        keys.KeyUp('A');
        Assert.True(keys.KeyUp('A'));
        Assert.Equal(2, _sent.Count);
    }

    [Fact]
    public void OctaveKeysShiftWithinThePianoAndSendNothing()
    {
        var keys = Keys();
        var changes = 0;
        keys.OctaveChanged += () => changes++;
        Assert.True(keys.KeyDown('X'));
        Assert.Equal(72, keys.Base);
        Assert.Equal("A W S E D F T G Y H U J K = C5–C6 · Z/X octave down/up", keys.Describe());
        for (var i = 0; i < 10; i++)
        {
            keys.KeyDown('X');
        }

        Assert.Equal(ComputerKeyboard.HighestBase, keys.Base);
        keys.KeyDown('K');
        Assert.Equal(108, _sent[^1][1]);
        for (var i = 0; i < 20; i++)
        {
            keys.KeyDown('Z');
        }

        Assert.Equal(ComputerKeyboard.LowestBase, keys.Base);
        keys.KeyDown('A');
        Assert.Equal(24, _sent[^1][1]);
        Assert.Equal(9, changes); // C4 up to C7, then down to C1; presses past the ends change nothing
    }

    [Fact]
    public void AKeyReleasesThePitchItPressedAfterAnOctaveShift()
    {
        var keys = Keys();
        keys.KeyDown('A');
        keys.KeyDown('X');
        keys.KeyUp('A');
        Assert.Equal([0x80, 60, 0], _sent[^1]);
        keys.KeyDown('A');
        Assert.Equal([0x90, 72, ComputerKeyboard.Velocity], _sent[^1]);
    }

    [Fact]
    public void ReleaseAllSendsNoteOffForEveryHeldKey()
    {
        var keys = Keys();
        keys.KeyDown('A');
        keys.KeyDown('D');
        _sent.Clear();
        keys.ReleaseAll();
        Assert.Equal([60, 64], _sent.Select(m => (int)m[1]).Order());
        Assert.All(_sent, m => Assert.Equal(0x80, m[0]));
        keys.KeyUp('A');
        Assert.Equal(2, _sent.Count);
    }

    [Fact]
    public async Task KeysGoThroughTheSharedInputPathIntoPractice()
    {
        // C4 E4 G4, then the C major chord: graded by the same parser, connection gate and practice rules as a piano.
        var events = new List<PracticeEvent> { new(1, 1, [60]), new(1, 2, [64]), new(1, 3, [67]), new(1, 4, [60, 64, 67]) };
        var session = new PracticeSession(events, null, 1);
        using var input = new InputConnections<string, Link>();
        input.NoteReceived += (connection, note) =>
        {
            if (input.IsCurrent(connection) && note.IsPlayedNote)
            {
                session.Play(note.Pitch, 0);
            }
        };
        Assert.True(await input.ConnectAsync("keys", attempt => new Link(new ComputerKeyboard(attempt.Emit)), _ => Task.CompletedTask));
        var keys = input.ConnectedLink!.Keys;
        foreach (var key in "ADG")
        {
            keys.KeyDown(key);
            keys.KeyUp(key);
        }

        foreach (var key in "ADG")
        {
            keys.KeyDown(key);
        }

        Assert.True(session.Finished);
    }

    private sealed class Link(ComputerKeyboard keys) : IDisposable
    {
        public ComputerKeyboard Keys { get; } = keys;

        public void Dispose() => Keys.ReleaseAll();
    }
}
