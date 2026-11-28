using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>
/// Runs the real verovio.dll on the bundled MusicXML and checks R1 against the shared expected events.
/// Needs VEROVIO_DIR (folder with verovio.dll and data/); CI sets it after building Verovio.
/// </summary>
public class VerovioTests
{
    private static readonly string? Dir = Environment.GetEnvironmentVariable("VEROVIO_DIR");
    private static readonly Lazy<bool> Init = new(() =>
    {
        if (Dir is null) return false;
        VerovioToolkit.UseLibraryFrom(Dir);
        return true;
    });

    [Theory]
    [MemberData(nameof(FixtureTests.Scores), MemberType = typeof(FixtureTests))]
    public void RealVerovioMatchesExpectedEvents(string name)
    {
        if (!Init.Value) return; // not configured locally; CI always sets VEROVIO_DIR
        using var tk = new VerovioToolkit(Path.Combine(Dir!, "data"));
        tk.SetOptions(new() { ["xmlIdSeed"] = 1 });
        var live = tk.LoadTimeline(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "scores", name + ".musicxml")));
        var exported = FixtureTests.LoadTimeline(name);
        foreach (var hands in Enum.GetValues<Hands>())
        {
            var a = live.ExpectedEvents(hands);
            var b = exported.ExpectedEvents(hands);
            Assert.Equal(b.Select(e => (e.Quarter, e.Measure, e.Beat, string.Join(",", e.Pitches), string.Join(",", e.NoteIds))),
                         a.Select(e => (e.Quarter, e.Measure, e.Beat, string.Join(",", e.Pitches), string.Join(",", e.NoteIds))));
        }
        Assert.StartsWith("6.4.1", tk.Version);
        var page = SvgForDirect2D.Normalize(tk.RenderToSvg(1));
        Assert.Contains($"id=\"{live.ExpectedEvents(Hands.Both)[0].NoteIds[0]}\"", page.Svg);
    }
}
