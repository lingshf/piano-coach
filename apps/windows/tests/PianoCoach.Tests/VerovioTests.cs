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
    [MemberData(nameof(ComplexFixtureTests.Scores), MemberType = typeof(ComplexFixtureTests))]
    public void DemoAndFollowingUsePerformanceOrder(string name)
    {
        if (!Init.Value)
        {
            return;
        }

        using var tk = new VerovioToolkit(Path.Combine(Dir!, "data"));
        var doc = ScoreDocument.Load(tk, File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, "complex", "scores", name + ".musicxml")));
        var timeline = doc.Timeline;
        var map = timeline.TempoMap;
        var demo = timeline.PerformancePlaybackNotes();
        foreach (var hands in Enum.GetValues<Hands>())
        {
            // Every expected event sounds in the demo at its performance time (R8.7), in the hand it belongs to. Verovio
            // rolls arpeggios and plays on-beat graces first, so such notes may start up to half a quarter later (as ScoreTimeline maps them).
            var notes = demo.Where(n => hands switch { Hands.Right => n.Staff == 1, Hands.Left => n.Staff == 2, _ => true }).ToList();
            var missing = timeline.ExpectedEvents(hands)
                .SelectMany(e => e.Pitches.Select(pitch => (e, pitch)))
                .Where(x => !notes.Any(n => n.Pitch == x.pitch && n.OnMs > ScoreTimeline.QuarterToMs(map, x.e.Quarter) - 1 && n.OnMs < ScoreTimeline.QuarterToMs(map, x.e.Quarter + 0.5) + 1))
                .ToList();
            Assert.True(missing.Count == 0, $"{hands}: {missing.Count} expected notes not in the demo, e.g. {string.Join("; ", missing.Take(4).Select(x => $"m{x.e.Measure}/{x.e.Occurrence} b{x.e.Beat} {x.pitch} want {ScoreTimeline.QuarterToMs(map, x.e.Quarter):0} got {string.Join(",", notes.Where(n => n.Pitch == x.pitch).Select(n => n.OnMs).OrderBy(o => Math.Abs(o - ScoreTimeline.QuarterToMs(map, x.e.Quarter))).Take(2).Select(o => o.ToString("0", System.Globalization.CultureInfo.InvariantCulture)))}"))}");
        }

        // Every drawn event can be followed: its first note lies in a located measure on its page (R8.11).
        foreach (var e in timeline.ExpectedEvents(Hands.Both))
        {
            var page = doc.Pages[doc.PageOf(e.NoteIds[0])];
            Assert.True(page.MeasureOfNote!.TryGetValue(e.NoteIds[0], out var m), $"m{e.Measure} note {e.NoteIds[0]} has no measure box");
            var box = page.Measures![m];
            Assert.True(box.Left >= 0 && box.Right <= 1 && box.Top >= 0 && box.Bottom <= 1 && box.Left < box.Right && box.Top < box.Bottom, $"m{e.Measure}: {box}");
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

    [Fact]
    public void GracedPrincipalsInTwoVoicesKeepTheirOwnDrawnNotes()
    {
        if (!Init.Value)
        {
            return;
        }

        // Verovio plays each on-beat grace first, moving the C4 principals (written q0 and q0.01) to q0.5 and q0.508.
        const string xml = """
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1"><measure number="1">
                <attributes><divisions>100</divisions><staves>1</staves>
                  <time><beats>4</beats><beat-type>4</beat-type></time><clef><sign>G</sign><line>2</line></clef>
                </attributes>
                <note><grace steal-time-following="50"/><pitch><step>G</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>100</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
                <backup><duration>100</duration></backup><forward><duration>1</duration></forward>
                <note><grace steal-time-following="50"/><pitch><step>A</step><octave>4</octave></pitch><voice>2</voice><type>eighth</type><staff>1</staff></note>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>100</duration><voice>2</voice><type>quarter</type><staff>1</staff></note>
              </measure></part>
            </score-partwise>
            """;
        using var tk = new VerovioToolkit(Path.Combine(Dir!, "data"));
        var events = tk.LoadTimeline(xml).ExpectedEvents(Hands.Both);
        System.Xml.Linq.XNamespace mei = "http://www.music-encoding.org/ns/mei";
        var principals = System.Xml.Linq.XDocument.Parse(tk.GetMei()).Descendants(mei + "layer")
            .OrderBy(l => (string?)l.Attribute("n"))
            .Select(l => (string)l.Descendants(mei + "note").Single(n => (string?)n.Attribute("pname") == "c").Attribute(System.Xml.Linq.XNamespace.Xml + "id")!);
        Assert.Equal([0.0, 0.01], events.Select(e => e.Quarter));
        Assert.Equal(principals, events.Select(e => Assert.Single(e.NoteIds)));
    }
}
