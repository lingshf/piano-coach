using PianoCoach.Score;

namespace PianoCoach.Tests;

public class OmrCompletenessTests
{
    private static readonly string Twinkle = File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "scores", "twinkle.musicxml"));

    /// <summary>A white page with these staves (five lines, ten pixels apart, each line one pixel thick) at these tops.</summary>
    private static byte[] Page(int width, int height, int[] tops, int frame = 0, int skipLine = -1)
    {
        var gray = Enumerable.Repeat((byte)250, width * height).ToArray();
        foreach (var top in tops)
        {
            for (var line = 0; line < 5; line++)
            {
                if (line == skipLine)
                {
                    continue;
                }

                for (var x = 40; x < width - 40; x++)
                {
                    gray[((top + (line * 10)) * width) + x] = 60;
                }
            }
        }

        for (var y = 0; y < height; y++)
        {
            for (var x = 0; x < frame; x++)
            {
                gray[(y * width) + x] = 20;
            }
        }

        return gray;
    }

    [Fact]
    public void StavesAreCountedEvenBehindAFrameOrWithALineLost()
    {
        int[] tops = [50, 120, 250, 320];
        Assert.Equal(4, OmrCompleteness.CountStaves(Page(400, 420, tops), 400, 420));
        Assert.Equal(4, OmrCompleteness.CountStaves(Page(400, 420, tops, frame: 60), 400, 420));
        Assert.Equal(4, OmrCompleteness.CountStaves(Page(400, 420, tops, skipLine: 2), 400, 420));
        Assert.Equal(0, OmrCompleteness.CountStaves(Page(400, 420, []), 400, 420));
    }

    [Fact]
    public void AudiverisSystemsAreSummedOverItsPages()
    {
        const string log = """
            INFO [p]            PeakGraph.java:310  | Systems: #1[1] #2[2]
            INFO [p#2]          PeakGraph.java:310  | Systems: #1[1, 2] #2[3, 4] #3[5, 6]
            """;
        Assert.Equal(5, OmrCompleteness.AudiverisSystems(log));
        Assert.Equal(0, OmrCompleteness.AudiverisSystems(""));
    }

    [Fact]
    public void AScoreCoveringItsPageIsComplete()
    {
        // Twinkle: 12 measures on two staves; its page has 4 staves (two systems).
        Assert.Null(OmrCompleteness.Incomplete(4, 2, [Twinkle]));
        Assert.Null(OmrCompleteness.Incomplete(0, 0, [Twinkle]));
    }

    [Fact]
    public void AFragmentOfThePageIsIncomplete()
    {
        // jialebi.png: 12 staves (6 grand-staff systems), read as 1 measure on one staff without a time signature.
        const string fragment = """
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>P</part-name></score-part></part-list>
            <part id="P1"><measure number="1"><attributes><divisions>1</divisions><clef><sign>F</sign><line>4</line></clef></attributes>
            <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration></note></measure></part></score-partwise>
            """;
        Assert.Equal("The page has 12 staves, but only 1 measure(s) were recognised.", OmrCompleteness.Incomplete(12, 1, [fragment]));
        Assert.Contains("only 12 measure", OmrCompleteness.Incomplete(28, 0, [Twinkle]), StringComparison.Ordinal);
        Assert.Equal("Audiveris found 7 systems on the page, but only 12 measure(s) were recognised.", OmrCompleteness.Incomplete(0, 7, [Twinkle]));
        Assert.Equal("No time signature was recognised.", OmrCompleteness.Incomplete(0, 0, [fragment]));

        var silentBass = Twinkle.Replace("<staff>2</staff>", "<staff>2</staff><rest/>", StringComparison.Ordinal);
        Assert.NotEqual(Twinkle, silentBass);
        Assert.Null(OmrCompleteness.Incomplete(4, 2, [silentBass])); // one of two staves empty is not "most"
        var silent = silentBass.Replace("<staff>1</staff>", "<staff>1</staff><rest/>", StringComparison.Ordinal);
        Assert.Equal("2 of 2 staves have no notes.", OmrCompleteness.Incomplete(4, 2, [silent]));
    }

    [Fact]
    public void AShortPieceOnOneSystemIsComplete()
    {
        // One measure on one grand-staff system: the last (here only) system may hold a single measure.
        Assert.Null(OmrCompleteness.Incomplete(2, 1, [GrandStaff(measures: 1)]));
        // Six systems still need eleven measures.
        Assert.Contains("only 10 measure", OmrCompleteness.Incomplete(12, 6, [GrandStaff(measures: 10)]), StringComparison.Ordinal);
        Assert.Null(OmrCompleteness.Incomplete(12, 6, [GrandStaff(measures: 11)]));
    }

    [Fact]
    public void EmptyStavesAreCountedOverEveryMovement()
    {
        // Two movements, each a grand staff whose bass only rests: 2 of 4 staves are empty, which is not "most".
        Assert.Null(OmrCompleteness.Incomplete(4, 2, [GrandStaff(measures: 2), GrandStaff(measures: 2)]));
        Assert.Equal("4 of 4 staves have no notes.", OmrCompleteness.Incomplete(4, 2, [GrandStaff(2, trebleRests: true), GrandStaff(2, trebleRests: true)]));
    }

    // A 4/4 grand staff: a C5 whole note per measure in the treble (or a rest), a whole rest in the bass.
    private static string GrandStaff(int measures, bool trebleRests = false)
    {
        var treble = trebleRests ? "<rest/>" : "<pitch><step>C</step><octave>5</octave></pitch>";
        var body = string.Concat(Enumerable.Range(1, measures).Select(m =>
            $"<measure number=\"{m}\">{(m == 1 ? "<attributes><divisions>1</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves></attributes>" : "")}" +
            $"<note>{treble}<duration>4</duration><staff>1</staff></note><backup><duration>4</duration></backup>" +
            "<note><rest/><duration>4</duration><staff>2</staff></note></measure>"));
        return $"<score-partwise version=\"4.0\"><part-list><score-part id=\"P1\"><part-name>P</part-name></score-part></part-list><part id=\"P1\">{body}</part></score-partwise>";
    }

    [Fact]
    public void OnlyImagesThatCanBeEnlargedAreDecoded()
    {
        Assert.True(OmrResolution.CanEnlarge(549, 680));
        Assert.False(OmrResolution.CanEnlarge(5000, 4000));
        Assert.False(OmrResolution.CanEnlarge(100_000, 100_000));
    }
}
