using System.IO.Compression;
using System.Text;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>W8 import rules, matching the Apple and Android import rules.</summary>
public class ScoreImportTests
{
    private const string Score = "<?xml version=\"1.0\" encoding=\"UTF-16\"?>\n<!DOCTYPE score-partwise PUBLIC \"-//Recordare//DTD MusicXML 4.0 Partwise//EN\" \"http://www.musicxml.org/dtds/partwise.dtd\">\n<!-- c -->\n<score-partwise version=\"4.0\"><work><work-title>Ode</work-title></work></score-partwise>";

    private static ImportFailure Fails(byte[] data) => Assert.Throws<ScoreImportException>(() => ScoreImport.MusicXml(data)).Reason;

    private static byte[] Zip(params (string Name, byte[] Data)[] entries)
    {
        using var memory = new MemoryStream();
        using (var zip = new ZipArchive(memory, ZipArchiveMode.Create, true))
        {
            foreach (var (name, data) in entries)
            {
                using var stream = zip.CreateEntry(name).Open();
                stream.Write(data);
            }
        }

        return memory.ToArray();
    }

    [Fact]
    public void DecodesUtf8AndBomEncodingsStrictlyAndRewritesTheDeclaration()
    {
        foreach (var data in new[]
        {
            Encoding.UTF8.GetBytes(Score),
            [0xEF, 0xBB, 0xBF, .. Encoding.UTF8.GetBytes(Score)],
            [0xFF, 0xFE, .. Encoding.Unicode.GetBytes(Score)],
            [0xFE, 0xFF, .. Encoding.BigEndianUnicode.GetBytes(Score)],
        })
        {
            var text = ScoreImport.MusicXml(data);
            Assert.StartsWith("<?xml version=\"1.0\" encoding=\"UTF-8\"?>", text, StringComparison.Ordinal);
            Assert.Contains("<work-title>Ode</work-title>", text, StringComparison.Ordinal);
        }

        Assert.Equal(ImportFailure.NotMusicXml, Fails(Encoding.Unicode.GetBytes(Score)));
        Assert.Equal(ImportFailure.NotMusicXml, Fails([.. Encoding.UTF8.GetBytes("<score-partwise>"), 0xC3, 0x28]));
        Assert.Equal(ImportFailure.Empty, Fails([]));
    }

    [Theory]
    [InlineData("<score-timewise/>", "score-timewise")]
    [InlineData("<?xml version='1.0'?><!DOCTYPE x [<!ENTITY a '>'>]><score-partwise>", "score-partwise")]
    [InlineData("<html><score-partwise/></html>", "html")]
    [InlineData("text<score-partwise/>", null)]
    [InlineData("<!-- open", null)]
    public void RootElementSkipsOnlyTheProlog(string text, string? root) => Assert.Equal(root, ScoreImport.RootElement(text));

    [Fact]
    public void RefusesAnotherRootElement() => Assert.Equal(ImportFailure.NotMusicXml, Fails(Encoding.UTF8.GetBytes("<?xml version=\"1.0\"?><html/>")));

    [Fact]
    public void MxlUsesTheContainerRootfile()
    {
        var container = Encoding.UTF8.GetBytes("<container><rootfiles><rootfile full-path=\"score/main.musicxml\"/></rootfiles></container>");
        var data = Zip(
            ("mimetype", Encoding.ASCII.GetBytes("application/vnd.recordare.musicxml")),
            ("META-INF/container.xml", container),
            ("other.xml", Encoding.UTF8.GetBytes("<score-partwise><work><work-title>Other</work-title></work></score-partwise>")),
            ("score/main.musicxml", Encoding.UTF8.GetBytes(Score)));
        Assert.Contains("Ode", ScoreImport.MusicXml(data), StringComparison.Ordinal);
    }

    [Fact]
    public void MxlWithoutContainerUsesTheFirstScoreEntry()
    {
        var data = Zip(("META-INF/other.xml", [1]), ("a.xml", Encoding.UTF8.GetBytes(Score)));
        Assert.Contains("Ode", ScoreImport.MusicXml(data), StringComparison.Ordinal);
    }

    [Fact]
    public void MxlLimitsCountEveryEntry()
    {
        var tooMany = Enumerable.Range(0, ScoreImport.MaxEntries).Select(i => ($"d{i}/", Array.Empty<byte>())).Append(("a.xml", Encoding.UTF8.GetBytes(Score)));
        Assert.Equal(ImportFailure.TooLarge, Fails(Zip([.. tooMany])));

        // Two skipped entries that together unpack past 20 MB are refused even though the score itself is small.
        var half = new byte[(ScoreImport.MaxBytes / 2) + 1];
        Assert.Equal(ImportFailure.TooLarge, Fails(Zip(("a.xml", Encoding.UTF8.GetBytes(Score)), ("b.bin", half), ("c.bin", half))));
    }

    [Fact]
    public void MxlRefusesDuplicateNamesAndBrokenArchives()
    {
        var score = Encoding.UTF8.GetBytes(Score);
        Assert.Equal(ImportFailure.NotMusicXml, Fails(Zip(("a.xml", score), ("a.xml", score))));
        Assert.Equal(ImportFailure.NotMusicXml, Fails([0x50, 0x4B, 0x03, 0x04, 1, 2, 3]));
    }

    [Fact]
    public void ReadBoundedStopsPast20Mb()
    {
        using var big = new MemoryStream(new byte[ScoreImport.MaxBytes + 1]);
        Assert.Equal(ImportFailure.TooLarge, Assert.Throws<ScoreImportException>(() => ScoreImport.ReadBounded(big)).Reason);
        using var ok = new MemoryStream(new byte[ScoreImport.MaxBytes]);
        Assert.Equal(ScoreImport.MaxBytes, ScoreImport.ReadBounded(ok).Length);
    }

    [Theory]
    [InlineData(@"C:\x\Ode.mxl", "Ode 3.musicxml")]
    [InlineData("Hymn.MXL", "Hymn.musicxml")]
    [InlineData("ode.MXL", "ode 3.musicxml")]
    [InlineData("a:b?\u0001.xml", "ab.musicxml")]
    [InlineData("...", "Score.musicxml")]
    public void StoredNameIsSafeAndUnique(string original, string expected) =>
        Assert.Equal(expected, ScoreImport.StoredName(original, ["Ode.musicxml", "ODE 2.musicxml"]));
}
