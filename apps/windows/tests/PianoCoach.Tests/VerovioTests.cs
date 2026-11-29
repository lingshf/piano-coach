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
        if (Dir is null)
        {
            return false;
        }

        VerovioToolkit.UseLibraryFrom(Dir);
        return true;
    });

    [Theory]
    [MemberData(nameof(ComplexFixtureTests.Scores), MemberType = typeof(ComplexFixtureTests))]
    public void RealVerovioLoadsComplexScoresInPerformanceOrder(string name)
    {
        if (!Init.Value)
        {
            return;
        }

        using var tk = new VerovioToolkit(Path.Combine(Dir!, "data"));
        var xml = File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "complex", "scores", name + ".musicxml"));
        var live = tk.LoadTimeline(xml);
        var performance = PerformanceScore.TryParse(xml)!;
        foreach (var hands in Enum.GetValues<Hands>())
        {
            var want = performance.Events(hands);
            var got = live.ExpectedEvents(hands);
            Assert.Equal(want.Select(e => (e.Measure, e.Occurrence, string.Join(",", e.Pitches))), got.Select(e => (e.Measure, e.Occurrence, string.Join(",", e.Pitches))));
            var undrawn = got.Where(e => e.NoteIds.Count == 0).ToList();
            Assert.True(undrawn.Count == 0, $"{hands}: {undrawn.Count} events without drawn notes, e.g. {string.Join("; ", undrawn.Take(4).Select(e => $"q{e.Quarter} m{e.Measure} b{e.Beat} [{string.Join(",", e.Pitches)}]"))}");
        }
    }

    [Theory]
    [MemberData(nameof(FixtureTests.Scores), MemberType = typeof(FixtureTests))]
    public void RealVerovioMatchesExpectedEvents(string name)
    {
        if (!Init.Value)
        {
            return; // not configured locally; CI always sets VEROVIO_DIR
        }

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

    [Theory]
    [MemberData(nameof(FixtureTests.Scores), MemberType = typeof(FixtureTests))]
    public void AppLayoutKeepsExpectedEventsAndFindsEveryNote(string name)
    {
        if (!Init.Value)
        {
            return;
        }

        using var tk = new VerovioToolkit(Path.Combine(Dir!, "data"));
        var doc = ScoreDocument.Load(tk, File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "scores", name + ".musicxml")));
        var exported = FixtureTests.LoadTimeline(name);
        Assert.Equal(exported.ExpectedEvents(Hands.Both).SelectMany(e => e.NoteIds), doc.Timeline.ExpectedEvents(Hands.Both).SelectMany(e => e.NoteIds));
        Assert.NotEmpty(doc.Pages);
        foreach (var id in doc.Timeline.ExpectedEvents(Hands.Both).SelectMany(e => e.NoteIds))
        {
            var p = doc.PageOf(id);
            Assert.InRange(p, 0, doc.Pages.Count - 1);
            Assert.Contains($"id=\"{id}\"", doc.Pages[p].Svg);
        }
    }

    [Fact]
    public async Task LoaderRunsLoadsOneAtATimeOffTheCallerAndThenDisposes()
    {
        if (!Init.Value)
        {
            return;
        }

        var names = Directory.GetFiles(Path.Combine(FixtureTests.FixturesDir, "scores"), "*.musicxml").Select(p => Path.GetFileNameWithoutExtension(p)).ToList();
        var loader = new ScoreLoader(new VerovioToolkit(Path.Combine(Dir!, "data")));
        var docs = await Task.WhenAll(names.Select(n => loader.LoadAsync(File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "scores", n + ".musicxml")))));
        for (var i = 0; i < names.Count; i++)
        {
            Assert.Equal(FixtureTests.LoadTimeline(names[i]).ExpectedEvents(Hands.Both).Select(e => (e.Measure, e.Beat, string.Join(",", e.Pitches))), docs[i].Timeline.ExpectedEvents(Hands.Both).Select(e => (e.Measure, e.Beat, string.Join(",", e.Pitches))));
        }

        loader.Dispose();
        await Assert.ThrowsAsync<ObjectDisposedException>(() => loader.LoadAsync("<score-partwise/>"));
    }
}
