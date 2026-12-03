using PianoCoach.Score;

namespace PianoCoach.Tests;

public class OmrRepairTests
{
    private static string Rejected(string name) =>
        File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "complex", "rejected", name + ".musicxml"));

    [Fact]
    public void AVoltaGroupWithoutARepeatIsLeftOutSoEachMeasurePlaysOnce()
    {
        var xml = Rejected("volta-without-repeat");
        var e = Assert.Throws<UnsupportedScoreException>(() => PerformanceScore.TryParse(xml));
        Assert.Equal((1, 2), e.OrphanVolta);

        var repaired = OmrRepair.WithoutEndings(xml, 1, 2);
        var score = PerformanceScore.TryParse(repaired)!;
        Assert.Equal([1, 2, 3, 4], score.Events(Hands.Both).Select(ev => ev.Measure));
        Assert.DoesNotContain("<ending", repaired, StringComparison.Ordinal);
        Assert.StartsWith("<?xml version=\"1.0\" encoding=\"UTF-8\"?>", repaired, StringComparison.Ordinal);
    }

    [Fact]
    public void OnlyTheRejectedGroupLosesItsEndings()
    {
        var xml = Rejected("volta-without-repeat");
        var repaired = OmrRepair.WithoutEndings(xml, 2, 2);
        Assert.Contains("<ending number=\"1\" type=\"start\" />", repaired, StringComparison.Ordinal);
        Assert.DoesNotContain("<ending number=\"2\"", repaired, StringComparison.Ordinal);
    }

    [Fact]
    public void OtherRejectionsCarryNoVolta()
    {
        var e = Assert.Throws<UnsupportedScoreException>(() => PerformanceScore.TryParse(Rejected("volta-missing-pass")));
        Assert.Null(e.OrphanVolta);
    }
}
