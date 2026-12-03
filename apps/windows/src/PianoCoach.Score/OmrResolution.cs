namespace PianoCoach.Score;

/// <summary>
/// Audiveris reads staves whose lines are about 20 pixels apart (a 300 dpi scan); it ignores a sheet whose interline
/// (distance between staff lines) is only a few pixels, as in a small screenshot. Such images are enlarged before
/// recognition: the interline is estimated from the pixels, or taken from Audiveris's own report after a failed run.
/// </summary>
public static class OmrResolution
{
    /// <summary>The interline an image is enlarged to.</summary>
    public const double TargetInterline = 20;

    /// <summary>Images with a smaller estimated interline are enlarged before recognition.</summary>
    public const double MinInterline = 14;

    /// <summary>Audiveris refuses larger images ("Too large image: … vs 20,000,000 max").</summary>
    public const long MaxPixels = 20_000_000;

    /// <summary>Audiveris's global binarization threshold: a page whose paper is not lighter is left alone.</summary>
    public const int AudiverisThreshold = 140;

    private const double MinFactor = 1.1;
    private const int MaxThickness = 8;
    private const double ToneGamma = 3;

    /// <summary>The longest time Audiveris is given for one step of a page, on the second attempt.</summary>
    public const int MaxStepTimeout = 1200;

    /// <summary>
    /// Seconds Audiveris may spend on one step of a page with this many pixels. Its own limit, 120 seconds, is too
    /// short for a full page on a slow or cold start (BEAMS on an A4 page at 300 dpi, 8.7 megapixels, can take longer):
    /// 30 seconds per megapixel, at least 180 and at most 600, in whole tens.
    /// </summary>
    public static int StepTimeout(long pixels)
    {
        var seconds = Math.Ceiling(Math.Max(0, pixels) / 1e6 * 30 / 10) * 10;
        return (int)Math.Clamp(seconds, 180, 600);
    }

    /// <summary>The limit for the one automatic retry after a step ran out of time: twice as long.</summary>
    public static int LongerStepTimeout(int seconds) => Math.Clamp(seconds * 2, 240, MaxStepTimeout);

    /// <summary>
    /// The staff interline of a grayscale image (one byte per pixel, row by row, 0 black), or null when no regular
    /// staff lines are seen. Like Audiveris it uses vertical runs: the most common distance between the starts of two
    /// successive thin black runs in a column is the distance between staff lines.
    /// </summary>
    public static double? EstimateInterline(ReadOnlySpan<byte> gray, int width, int height)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(width);
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(height);
        CheckSize(gray, width, height);

        return Interline(gray, width, height, Threshold(gray[..(width * height)]));
    }

    /// <summary>
    /// A tone curve (a table from gray level to gray level) that darkens faint ink, or null for a page too dark to
    /// tell paper from ink. A small screenshot draws staff lines one pixel thick in light gray; enlarged, they can fade
    /// into the paper when Audiveris binarizes the page ("No system found"). The curve 255·(v / paper)^3, with the
    /// paper the median gray, makes the paper white and pulls faint lines well below it, keeping their shading.
    /// It is a second attempt only: on an image Audiveris already reads, it costs notes.
    /// </summary>
    public static byte[]? ToneCurve(ReadOnlySpan<byte> gray, int width, int height)
    {
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(width);
        ArgumentOutOfRangeException.ThrowIfNegativeOrZero(height);
        CheckSize(gray, width, height);
        var paper = Median(gray[..(width * height)]);
        if (paper <= AudiverisThreshold)
        {
            return null; // a dark or photographic page: leave it to Audiveris
        }

        var curve = new byte[256];
        for (var v = 0; v < 256; v++)
        {
            curve[v] = (byte)Math.Round(255 * Math.Pow(Math.Min(1, v / (double)paper), ToneGamma));
        }

        return curve;
    }

    private static void CheckSize(ReadOnlySpan<byte> gray, int width, int height)
    {
        if (gray.Length < (long)width * height)
        {
            throw new ArgumentException("The pixel buffer is smaller than width × height.", nameof(gray));
        }
    }

    private static int Median(ReadOnlySpan<byte> gray)
    {
        Span<long> histogram = stackalloc long[256];
        foreach (var value in gray)
        {
            histogram[value]++;
        }

        long seen = 0;
        for (var v = 0; v < 256; v++)
        {
            seen += histogram[v];
            if (seen * 2 >= gray.Length)
            {
                return v;
            }
        }

        return 255;
    }

    private static double? Interline(ReadOnlySpan<byte> gray, int width, int height, int threshold)
    {
        var periods = new int[height + 1];
        var total = 0;
        for (var x = 0; x < width; x++)
        {
            var previousStart = -1;
            var y = 0;
            while (y < height)
            {
                if (gray[(y * width) + x] > threshold)
                {
                    y++;
                    continue;
                }

                var start = y;
                while (y < height && gray[(y * width) + x] <= threshold)
                {
                    y++;
                }

                if (y - start > MaxThickness)
                {
                    previousStart = -1; // a stem, beam or note head, not a staff line
                    continue;
                }

                if (previousStart >= 0 && start - previousStart >= 3)
                {
                    periods[start - previousStart]++;
                    total++;
                }

                previousStart = start;
            }
        }

        var mode = 0;
        for (var p = 3; p < periods.Length; p++)
        {
            if (periods[p] > periods[mode])
            {
                mode = p;
            }
        }

        // A staff contributes four line-to-line distances in every column it crosses.
        if (mode == 0 || periods[mode] < Math.Max(8, width / 10))
        {
            return null;
        }

        double weight = 0, sum = 0;
        for (var p = mode - 1; p <= mode + 1 && p < periods.Length; p++)
        {
            weight += periods[p];
            sum += periods[p] * (double)p;
        }

        // Without staves the distances are spread out rather than gathered at one interline.
        return weight < total * 0.15 ? null : sum / weight;
    }

    /// <summary>How much to enlarge an image with this interline: 1 when it is large enough; never past <see cref="MaxPixels"/>.</summary>
    public static double UpscaleFactor(double interline, int width, int height)
    {
        if (interline <= 0 || interline >= MinInterline)
        {
            return 1;
        }

        var factor = Math.Min(TargetInterline / interline, Math.Sqrt(MaxPixels / ((double)width * height)));
        return factor < MinFactor ? 1 : factor;
    }

    /// <summary>
    /// Whether an image of this size could be enlarged at all within <see cref="MaxPixels"/>. Checked from the file's
    /// header before its pixels are decoded, so a huge image is never decoded whole: Audiveris reads (or refuses) it.
    /// </summary>
    public static bool CanEnlarge(int width, int height) =>
        width > 0 && height > 0 && (double)width * height * MinFactor * MinFactor <= MaxPixels;

    /// <summary>The enlarged size, rounded down so it stays within <see cref="MaxPixels"/>.</summary>
    public static (int Width, int Height) Scaled(int width, int height, double factor) =>
        ((int)Math.Floor(width * factor), (int)Math.Floor(height * factor));

    /// <summary>Otsu's threshold: pixels at or below it are ink.</summary>
    private static int Threshold(ReadOnlySpan<byte> gray)
    {
        Span<long> histogram = stackalloc long[256];
        foreach (var value in gray)
        {
            histogram[value]++;
        }

        double total = gray.Length, sumAll = 0;
        for (var i = 0; i < 256; i++)
        {
            sumAll += i * (double)histogram[i];
        }

        double sumBelow = 0, countBelow = 0, best = -1;
        var threshold = 127;
        for (var t = 0; t < 255; t++)
        {
            countBelow += histogram[t];
            sumBelow += t * (double)histogram[t];
            var countAbove = total - countBelow;
            if (countBelow == 0 || countAbove == 0)
            {
                continue;
            }

            var meanBelow = sumBelow / countBelow;
            var meanAbove = (sumAll - sumBelow) / countAbove;
            var between = countBelow * countAbove * (meanBelow - meanAbove) * (meanBelow - meanAbove);
            if (between > best)
            {
                best = between;
                threshold = t;
            }
        }

        return threshold;
    }
}
