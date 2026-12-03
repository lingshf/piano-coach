using PianoCoach.Score;

namespace PianoCoach.Tests;

public sealed class OmrResolutionTests
{
    /// <summary>A white page with staves of five lines (interline apart), note-like blobs and stems, and a text line.</summary>
    private static byte[] Page(int width, int height, double interline, int thickness = 1, byte ink = 0)
    {
        var page = new byte[width * height];
        Array.Fill(page, (byte)250);
        void Box(int x0, int y0, int w, int h)
        {
            for (var y = Math.Max(0, y0); y < Math.Min(height, y0 + h); y++)
            {
                for (var x = Math.Max(0, x0); x < Math.Min(width, x0 + w); x++)
                {
                    page[(y * width) + x] = ink;
                }
            }
        }

        var staff = (int)Math.Ceiling(interline * 4) + thickness;
        var top = (int)(interline * 3);
        for (var s = 0; top + staff < height - (int)(interline * 2); s++, top += (int)(interline * 9))
        {
            for (var line = 0; line < 5; line++)
            {
                Box(width / 20, top + (int)Math.Round(line * interline), width * 18 / 20, thickness);
            }

            for (var x = width / 10; x < width * 9 / 10; x += Math.Max(4, (int)(interline * 3)))
            {
                var head = top + (int)(interline * ((x / 7 % 8) / 2.0));
                Box(x, head, (int)Math.Ceiling(interline * 1.2), (int)Math.Ceiling(interline));
                Box(x + (int)interline, head - (int)(interline * 3), Math.Max(1, thickness), (int)(interline * 3));
            }
        }

        for (var x = width / 20; x < width / 2; x += 3)
        {
            Box(x, 1, 2, x % 5 == 0 ? 3 : 2);
        }

        return page;
    }

    [Theory]
    [InlineData(5.0, 1)]
    [InlineData(5.5, 1)]
    [InlineData(8.0, 1)]
    [InlineData(12.0, 2)]
    [InlineData(20.0, 2)]
    [InlineData(25.0, 3)]
    public void EstimatesTheDistanceBetweenStaffLines(double interline, int thickness)
    {
        int width = 600, height = (int)(interline * 60);
        var estimate = OmrResolution.EstimateInterline(Page(width, height, interline, thickness), width, height);
        Assert.NotNull(estimate);
        Assert.InRange(estimate.Value, interline - 0.8, interline + 0.8);
    }

    [Fact]
    public void GreyAntialiasedLinesAreStillInk()
    {
        int width = 500, height = 400;
        var estimate = OmrResolution.EstimateInterline(Page(width, height, 6, ink: 120), width, height);
        Assert.InRange(estimate!.Value, 5.2, 6.8);
    }

    [Fact]
    public void NoStaffLinesGivesNoEstimate()
    {
        Assert.Null(OmrResolution.EstimateInterline(Enumerable.Repeat((byte)255, 300 * 200).ToArray(), 300, 200));
        var noise = new byte[300 * 200];
        Array.Fill(noise, (byte)255);
        var random = new Random(7);
        for (var i = 0; i < 3000; i++)
        {
            noise[random.Next(noise.Length)] = 0; // scattered specks: no regular line spacing
        }

        Assert.Null(OmrResolution.EstimateInterline(noise, 300, 200));
    }

    [Fact]
    public void LowResolutionIsEnlargedToTheTargetWithinTheAudiverisPixelLimit()
    {
        Assert.Equal(1, OmrResolution.UpscaleFactor(20, 2480, 3508));
        Assert.Equal(1, OmrResolution.UpscaleFactor(OmrResolution.MinInterline, 1000, 1000));
        Assert.Equal(4, OmrResolution.UpscaleFactor(5, 549, 680), 6); // jialebi.png
        Assert.Equal((2196, 2720), OmrResolution.Scaled(549, 680, 4));

        var capped = OmrResolution.UpscaleFactor(4, 2000, 2800);
        var (w, h) = OmrResolution.Scaled(2000, 2800, capped);
        Assert.True(capped < 5);
        Assert.InRange((long)w * h, OmrResolution.MaxPixels - 10_000, OmrResolution.MaxPixels);

        Assert.Equal(1, OmrResolution.UpscaleFactor(4, 4000, 4800)); // already at the limit: nothing to gain
        Assert.Equal(1, OmrResolution.UpscaleFactor(0, 100, 100));
    }

    [Fact]
    public void StepTimeoutGrowsWithThePageAndDoublesOnceForTheRetry()
    {
        Assert.Equal(180, OmrResolution.StepTimeout(549 * 680)); // never below Audiveris's 120 s, with room for a cold start
        Assert.Equal(270, OmrResolution.StepTimeout(2480L * 3508)); // A4 at 300 dpi: the page whose BEAMS step ran past 120 s
        Assert.Equal(600, OmrResolution.StepTimeout(OmrResolution.MaxPixels));
        Assert.Equal(540, OmrResolution.LongerStepTimeout(270));
        Assert.Equal(OmrResolution.MaxStepTimeout, OmrResolution.LongerStepTimeout(600));
    }

    [Fact]
    public void ToneCurveWhitensCreamPaperAndPullsFaintLinesBelowTheAudiverisThreshold()
    {
        var page = Enumerable.Repeat((byte)249, 100 * 100).ToArray(); // a cream screenshot
        page[5050] = 200; // a faint, enlarged staff line pixel

        var curve = OmrResolution.ToneCurve(page, 100, 100)!;

        Assert.Equal(255, curve[249]);
        Assert.Equal(255, curve[255]);
        Assert.Equal(0, curve[0]);
        Assert.InRange(curve[200], 1, OmrResolution.AudiverisThreshold - 1); // darkened, shading kept
        Assert.Null(OmrResolution.ToneCurve(Enumerable.Repeat((byte)120, 100).ToArray(), 10, 10)); // dark page
    }
}
