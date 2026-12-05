using System.Diagnostics;
using System.Xml.Linq;
using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>
/// Plays every score the app bundles from the first onset to the last in wait mode, both hands, right and left, feeding
/// exactly each onset's expected pitches (chords together, tied notes held and never struck again), the way the app
/// turns a score into practice. No onset may need a pitch the piano cannot play, nothing may throw, and every onset must
/// be graded within a small time budget so the window stays responsive.
/// </summary>
public class PlayThroughTests
{
    private const int LowestKey = 21;
    private const int HighestKey = 108;
    private static readonly string[] ComplexScores = ["fur-elise", "chopin-nocturne-op9-no2", "satie-gymnopedie-1"];
    private static readonly Hands[] AllHands = [Hands.Both, Hands.Right, Hands.Left];
    // A perceptible UI hitch; grading itself is microseconds, but the test runs alongside Verovio loads and GCs.
    private static readonly TimeSpan OnsetBudget = TimeSpan.FromMilliseconds(100);

    /// <summary>The scores the app bundles (PianoCoach.App.csproj: fixtures/scores, three fixtures/complex pieces, fixtures/library).</summary>
    public static TheoryData<string> BundledScores()
    {
        var data = new TheoryData<string>();
        foreach (var path in Directory.GetFiles(Path.Combine(FixtureTests.FixturesDir, "scores"), "*.musicxml")
            .Concat(ComplexScores.Select(n => Path.Combine(FixtureTests.FixturesDir, "complex", "scores", n + ".musicxml")))
            .Concat(Directory.GetFiles(Path.Combine(FixtureTests.FixturesDir, "library", "scores"), "*.musicxml")))
        {
            data.Add(Path.GetRelativePath(FixtureTests.FixturesDir, path).Replace('\\', '/'));
        }

        return data;
    }

    [Theory]
    [MemberData(nameof(BundledScores))]
    public void EveryBundledScorePlaysToItsEndInEachHand(string score)
    {
        var xml = File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, score));
        var performance = PerformanceScore.TryParse(xml) ?? throw new InvalidDataException(score);
        Assert.True(performance.Events(Hands.Both).Count > 0, $"{score}: no notes");
        foreach (var hands in new[] { Hands.Both, Hands.Right, Hands.Left })
        {
            var events = performance.Events(hands).Select(e => new PracticeEvent(
                e.Measure, e.Beat, e.Pitches, e.Quarter, e.Occurrence, e.Graces, e.Ornaments, e.Arpeggio)).ToList();
            if (events.Count > 0)
            {
                PlayThrough(events, $"{score} {hands}");
            }
        }
    }

    /// <summary>The app's own path, through the real Verovio timeline: the same onsets, each with notes to highlight.</summary>
    [Theory]
    [MemberData(nameof(BundledScores))]
    public void EveryBundledScorePlaysToItsEndThroughVerovio(string score)
    {
        if (!VerovioTests.Init.Value)
        {
            return;
        }

        var dir = VerovioTests.Dir!;
        var xml = File.ReadAllText(Path.Combine(FixtureTests.FixturesDir, score));
        var performance = PerformanceScore.TryParse(xml)!;
        ScoreTimeline timeline;
        lock (VerovioLock)
        {
            using var tk = new VerovioToolkit(Path.Combine(dir, "data"));
            timeline = tk.LoadTimeline(xml);
        }

        foreach (var hands in new[] { Hands.Both, Hands.Right, Hands.Left })
        {
            var expected = timeline.ExpectedEvents(hands);
            var parsed = performance.Events(hands);
            Assert.True(parsed.Count == expected.Count, $"{score} {hands}: {expected.Count} onsets drawn, {parsed.Count} in the score");
            for (var i = 0; i < expected.Count; i++)
            {
                Assert.True(expected[i].Pitches.SequenceEqual(parsed[i].Pitches), $"{score} {hands} onset {i} (m. {expected[i].Measure}): drawn pitches differ");
                Assert.True(expected[i].NoteIds.Count > 0, $"{score} {hands} onset {i} (m. {expected[i].Measure}): nothing to highlight");
            }

            if (expected.Count > 0)
            {
                PlayThrough([.. expected.Select(e => new PracticeEvent(e.Measure, e.Beat, e.Pitches, e.Quarter, e.Occurrence,
                    e.Graces ?? [], e.Ornaments ?? [], e.Arpeggio))], $"{score} {hands} (Verovio)");
            }
        }
    }

    /// <summary>
    /// A tie the reader would miss: a note whose notation says it is tied in (<c>&lt;tied type="stop"&gt;</c>) without the
    /// <c>&lt;tie type="stop"&gt;</c> that makes it a held note, so the player would have to strike a held key again.
    /// </summary>
    [Theory]
    [MemberData(nameof(BundledScores))]
    public void NoBundledScoreHasATiedInNoteTheReaderWouldExpectStruckAgain(string score)
    {
        var doc = XDocument.Load(Path.Combine(FixtureTests.FixturesDir, score));
        var missed = doc.Descendants().Where(n => n.Name.LocalName == "note")
            .Where(n => n.Descendants().Any(t => t.Name.LocalName == "tied" && (string?)t.Attribute("type") == "stop")
                && !n.Elements().Any(t => t.Name.LocalName == "tie" && (string?)t.Attribute("type") == "stop"))
            .Count();
        Assert.True(missed == 0, $"{score}: {missed} tied-in notes would be expected again");
    }

    private static readonly Lock VerovioLock = new();

    private static void PlayThrough(List<PracticeEvent> events, string where)
    {
        foreach (var (ev, i) in events.Select((e, i) => (e, i)))
        {
            Assert.True(ev.Pitches.Count > 0, $"{where}: onset {i} (m. {ev.Measure}) has nothing to play");
            Assert.True(ev.Pitches.All(p => p is >= LowestKey and <= HighestKey),
                $"{where}: onset {i} (m. {ev.Measure}) needs {string.Join(" ", ev.Pitches)}, outside the piano's 88 keys");
        }

        var session = new PracticeSession(events, goal: 1);
        var clock = Stopwatch.StartNew();
        var slowest = TimeSpan.Zero;
        long time = 0;
        for (var i = 0; i < events.Count; i++)
        {
            Assert.True(session.CurrentIndex == i, $"{where}: at onset {session.CurrentIndex}, want {i}");
            var started = clock.Elapsed;
            var result = GradeResult.Ignored;
            foreach (var pitch in events[i].Pitches)
            {
                result = session.Play(pitch, time += 10);
                Assert.True(result != GradeResult.Wrong, $"{where}: onset {i} (m. {events[i].Measure}) refused {pitch}");
            }

            var took = clock.Elapsed - started;
            slowest = took > slowest ? took : slowest;
            var want = i == events.Count - 1 ? GradeResult.GoalReached : GradeResult.EventCompleted;
            Assert.True(result == want, $"{where}: onset {i} (m. {events[i].Measure}) gave {result}, want {want}");
        }

        Assert.True(session.Finished && session.GoalReached, $"{where}: did not reach the end");
        Assert.True(slowest < OnsetBudget, $"{where}: slowest onset took {slowest.TotalMilliseconds:0.0} ms");
    }
}
