using System.Text.Json.Nodes;
using PianoCoach.Input;
using PianoCoach.Practice;
using PianoCoach.Score;

namespace PianoCoach.Tests;

/// <summary>Complex scores (R8) against fixtures/complex.</summary>
public class ComplexFixtureTests
{
    private static readonly string Dir = Path.Combine(FixtureTests.FixturesDir, "complex");

    public static TheoryData<string> Scores() =>
        [.. Directory.GetFiles(Path.Combine(Dir, "scores"), "*.musicxml").Select(p => Path.GetFileNameWithoutExtension(p))];

    public static TheoryData<string> PracticeFiles() =>
        [.. Directory.GetFiles(Path.Combine(Dir, "practice"), "*.json").Select(p => Path.GetFileName(p))];

    public static TheoryData<string> TempoFiles() =>
        [.. Directory.GetFiles(Path.Combine(Dir, "tempo"), "*.json").Select(p => Path.GetFileName(p))];

    private static readonly Dictionary<string, PerformanceScore> Cache = [];

    private static PerformanceScore Load(string name)
    {
        lock (Cache)
        {
            if (!Cache.TryGetValue(name, out var score))
            {
                score = PerformanceScore.TryParse(File.ReadAllText(Path.Combine(Dir, "scores", name + ".musicxml")))
                    ?? throw new InvalidDataException(name);
                Cache[name] = score;
            }

            return score;
        }
    }

    private static void Near(double want, double got, string what) => Assert.True(Math.Abs(want - got) < 1e-6, $"{what}: got {got}, want {want}");

    private static int[] Ints(JsonNode? node) => node is null ? [] : [.. node.AsArray().Select(p => p!.GetValue<int>())];

    private static Hands ParseHands(string hands) => hands switch { "right" => Hands.Right, "left" => Hands.Left, _ => Hands.Both };

    private static PracticeEvent ToPractice(JsonNode e) => new(
        e["measure"]!.GetValue<int>(),
        e["beat"]!.GetValue<double>(),
        Ints(e["pitches"]),
        e["quarter"]!.GetValue<double>(),
        e["occurrence"]!.GetValue<int>(),
        Ints(e["graces"]),
        Ints(e["ornaments"]),
        e["arpeggio"]?.GetValue<bool>() ?? false);

    private static void AssertEvents(JsonArray want, IReadOnlyList<PerformanceEvent> got, string where)
    {
        Assert.True(want.Count == got.Count, $"{where}: {got.Count} events, want {want.Count}");
        for (var i = 0; i < want.Count; i++)
        {
            var w = want[i]!;
            var g = got[i];
            var at = $"{where}[{i}]";
            Near(w["quarter"]!.GetValue<double>(), g.Quarter, $"{at} quarter");
            Assert.True(w["measure"]!.GetValue<int>() == g.Measure, $"{at} measure {g.Measure}");
            Assert.True(w["occurrence"]!.GetValue<int>() == g.Occurrence, $"{at} occurrence {g.Occurrence}");
            Near(w["beat"]!.GetValue<double>(), g.Beat, $"{at} beat");
            Assert.Equal(Ints(w["pitches"]), g.Pitches);
            Assert.Equal(Ints(w["graces"]), g.Graces);
            Assert.Equal(Ints(w["ornaments"]), g.Ornaments);
            Assert.True((w["arpeggio"]?.GetValue<bool>() ?? false) == g.Arpeggio, $"{at} arpeggio");
        }
    }

    [Theory]
    [MemberData(nameof(Scores))]
    public void PerformanceOrderMatchesFixture(string name) =>
        AssertScore(Load(name), JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, "expected", name + ".expected-events.json")))!, name);

    public static TheoryData<string> TieScores() =>
        [.. Directory.GetFiles(Path.Combine(Dir, "ties"), "*.musicxml").Select(p => Path.GetFileNameWithoutExtension(p))];

    // R8.4 shared tie ends: a note of another voice on a held note's notehead is part of it and not struck.
    [Theory]
    [MemberData(nameof(TieScores))]
    public void SharedTieEndsMatchFixture(string name) =>
        AssertScore(
            PerformanceScore.TryParse(File.ReadAllText(Path.Combine(Dir, "ties", name + ".musicxml"))) ?? throw new InvalidDataException(name),
            JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, "ties", name + ".expected-events.json")))!,
            name);

    private static void AssertScore(PerformanceScore score, JsonNode want, string name)
    {
        Near(want["tempo"]!.GetValue<double>(), score.Tempo, $"{name} tempo");
        var map = want["tempoMap"]!.AsArray();
        Assert.Equal(map.Count, score.TempoMap.Count);
        for (var i = 0; i < map.Count; i++)
        {
            Near(map[i]!["quarter"]!.GetValue<double>(), score.TempoMap[i].Quarter, $"{name} tempoMap[{i}].quarter");
            Near(map[i]!["bpm"]!.GetValue<double>(), score.TempoMap[i].Bpm, $"{name} tempoMap[{i}].bpm");
        }

        var measures = want["measures"]!.AsArray();
        Assert.Equal(measures.Count, score.Measures.Count);
        for (var i = 0; i < measures.Count; i++)
        {
            var m = measures[i]!;
            var g = score.Measures[i];
            Assert.True(m["measure"]!.GetValue<int>() == g.Measure && m["occurrence"]!.GetValue<int>() == g.Occurrence, $"{name} measures[{i}] = m{g.Measure}/{g.Occurrence}");
            Near(m["quarter"]!.GetValue<double>(), g.Quarter, $"{name} measures[{i}].quarter");
            Near(m["length"]!.GetValue<double>(), g.Length, $"{name} measures[{i}].length");
        }

        foreach (var (key, hands) in new[] { ("both", Hands.Both), ("right", Hands.Right), ("left", Hands.Left) })
        {
            AssertEvents(want[key]!.AsArray(), score.Events(hands), $"{name}/{key}");
        }
    }

    [Theory]
    [MemberData(nameof(PracticeFiles))]
    public void WaitModeMatchesFixture(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, "practice", file)))!;
        AssertEvents(fx["expected"]!.AsArray(), Load(fx["score"]!.GetValue<string>()).Events(ParseHands(fx["hands"]!.GetValue<string>())), file);
        var events = fx["expected"]!.AsArray().Select(e => ToPractice(e!)).ToList();
        var section = fx["section"] is { } s
            ? new Section(s["from"]!.GetValue<int>(), s["to"]!.GetValue<int>(), s["fromOccurrence"]?.GetValue<int>() ?? 1)
            : null;
        var session = new PracticeSession(events, section, fx["goal"]?.GetValue<int>() ?? PracticeSession.DefaultGoal);

        var step = 0;
        foreach (var input in fx["input"]!.AsArray())
        {
            var t = input!["t"]!.GetValue<long>();
            var type = input["type"]!.GetValue<string>();
            var where = $"{file} input[{step++}] t={t}";
            switch (type)
            {
                case "pause": session.Pause(t); continue;
                case "resume": session.Resume(t); continue;
            }

            var note = Note(type, input);
            var want = input["result"]?.GetValue<string>();
            if (!note.IsPlayedNote)
            {
                Assert.True(want is null, $"{where}: not a played note but fixture expects {want}");
                continue;
            }

            var got = Name(session.Play(note.Pitch, t));
            Assert.True(want == got, $"{where}: got {got}, want {want}");
        }

        FixtureTests.AssertReport(fx["report"]!, session.Report(fx["reportAt"]!.GetValue<long>()), file);
    }

    [Theory]
    [MemberData(nameof(TempoFiles))]
    public void TempoModeMatchesFixture(string file)
    {
        var fx = JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, "tempo", file)))!;
        var score = Load(fx["score"]!.GetValue<string>());
        AssertEvents(fx["expected"]!.AsArray(), score.Events(ParseHands(fx["hands"]!.GetValue<string>())), file);
        var map = fx["tempoMap"]!.AsArray().Select(t => new TempoPoint(t!["quarter"]!.GetValue<double>(), t["bpm"]!.GetValue<double>())).ToList();
        Assert.Equal(map, score.TempoMap.Select(t => new TempoPoint(t.Quarter, t.Bpm)));
        var section = fx["section"] is { } s
            ? new Section(s["from"]!.GetValue<int>(), s["to"]!.GetValue<int>(), s["fromOccurrence"]?.GetValue<int>() ?? 1)
            : null;
        var session = new TempoSession(
            [.. fx["expected"]!.AsArray().Select(e => ToPractice(e!))], section, map[0].Bpm,
            fx["tempoPercent"]!.GetValue<int>(), fx["countInBeats"]!.GetValue<int>(), map);

        var step = 0;
        foreach (var input in fx["input"]!.AsArray())
        {
            var t = input!["t"]!.GetValue<long>();
            var type = input["type"]!.GetValue<string>();
            var where = $"{file} input[{step++}] t={t}";
            switch (type)
            {
                case "start": session.Start(t); continue;
                case "pause": session.Pause(t); continue;
                case "resume": session.Resume(t); continue;
            }

            var note = Note(type, input);
            var got = note.IsPlayedNote ? Name(session.Play(note.Pitch, t)) : "ignored";
            Assert.True(input["result"]!.GetValue<string>() == got, $"{where}: got {got}, want {input["result"]}");
        }

        TempoTests.AssertReport(fx["report"]!, session.Report(fx["reportAt"]!.GetValue<long>()), file);
    }

    public static TheoryData<string> RejectedFiles() =>
        [.. Directory.GetFiles(Path.Combine(Dir, "rejected"), "*.musicxml").Select(p => Path.GetFileNameWithoutExtension(p))];

    [Theory]
    [MemberData(nameof(RejectedFiles))]
    public void AmbiguousStructureIsRejected(string name)
    {
        var reasons = JsonNode.Parse(File.ReadAllText(Path.Combine(Dir, "rejected", "rejected.json")))!.AsObject();
        Assert.True(reasons.ContainsKey(name), $"{name} missing from rejected.json");
        var xml = File.ReadAllText(Path.Combine(Dir, "rejected", name + ".musicxml"));
        var e = Assert.Throws<UnsupportedScoreException>(() => PerformanceScore.TryParse(xml));
        Assert.StartsWith("Measure ", e.Message, StringComparison.Ordinal);
    }

    [Theory]
    [InlineData(99999, true)]
    [InlineData(100000, false)]
    public void PerformanceOrderIsCappedAtExactlyMaxMeasuresPlayed(int times, bool accepted)
    {
        // Measure 1 repeated `times` times, then measure 2: times + 1 played measures.
        var xml = $$"""
            <score-partwise version="4.0"><part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
            <part id="P1">
            <measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes><note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration></note><barline location="right"><repeat direction="backward" times="{{times}}"/></barline></measure>
            <measure number="2"><note><pitch><step>D</step><octave>4</octave></pitch><duration>1</duration></note></measure>
            </part></score-partwise>
            """;
        if (accepted)
        {
            Assert.Equal(PerformanceScore.MaxMeasuresPlayed, PerformanceScore.TryParse(xml)!.Measures.Count);
        }
        else
        {
            var ex = Assert.Throws<UnsupportedScoreException>(() => PerformanceScore.TryParse(xml));
            Assert.Equal("Measure 2: the performance order passes 100000 played measures.", ex.Message);
        }
    }

    [Fact]
    public void SectionWithoutRepeatsKeepsTheMeasureRange()
    {
        PracticeEvent[] events = [new(1, 1, [60]), new(2, 1, [62]), new(3, 1, [64])];
        Assert.Equal([events[1], events[2]], new Section(2, 3).Select(events));
    }

    [Fact]
    public void SectionFollowsPerformanceOrderFromTheChosenOccurrence()
    {
        PracticeEvent[] events = [new(1, 1, [60]), new(2, 1, [62]), new(1, 1, [60], Occurrence: 2), new(2, 1, [62], Occurrence: 2), new(3, 1, [64])];
        Assert.Equal([events[2], events[3], events[4]], new Section(1, 3, 2).Select(events));
        Assert.Equal([events[0], events[1]], new Section(1, 2).Select(events));
        Assert.Empty(new Section(1, 3, 3).Select(events));
    }

    private static NoteMessage Note(string type, JsonNode input)
    {
        var pitch = (byte)input["pitch"]!.GetValue<int>();
        var bytes = type == "on"
            ? new byte[] { 0x90, pitch, (byte)input["velocity"]!.GetValue<int>() }
            : new byte[] { 0x80, pitch, 0 };
        return MidiParser.ParseMidi1(bytes)!.Value;
    }

    private static string Name<T>(T value) where T : Enum => char.ToLowerInvariant(value.ToString()[0]) + value.ToString()[1..];

    [Theory]
    [InlineData("")]
    [InlineData(" xmlns=\"urn:example:musicxml\"")]
    public void StaffGrowthIsMovedUpFrontWithOrWithoutADefaultNamespace(string ns)
    {
        var xml = $"""
            <score-partwise version="4.0"{ns}>
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1">
                <measure number="1"><attributes><divisions>1</divisions><staves>1</staves></attributes>
                  <note><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><staff>1</staff></note>
                </measure>
                <measure number="2"><attributes><staves>2</staves></attributes>
                  <note><pitch><step>C</step><octave>3</octave></pitch><duration>1</duration><staff>2</staff></note>
                </measure>
              </part>
            </score-partwise>
            """;
        Assert.Equal(xml, ScoreImport.MusicXml(System.Text.Encoding.UTF8.GetBytes(xml)));
        Assert.Equal(2, PerformanceScore.TryParse(xml)!.PartStaves[0]);
        var prepared = System.Xml.Linq.XDocument.Parse(VerovioToolkit.StaffCountsUpFront(xml));
        Assert.Equal(["2", "2"], prepared.Descendants().Where(e => e.Name.LocalName == "staves").Select(e => e.Value));
    }

    [Fact]
    public void LateDrawnPrincipalsAreNotSharedBetweenWrittenNotes()
    {
        const string xml = """
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1"><measure number="1">
                <attributes><divisions>4</divisions><staves>1</staves></attributes>
                <note><grace/><pitch><step>G</step><octave>4</octave></pitch><voice>1</voice><staff>1</staff></note>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
                <backup><duration>4</duration></backup><forward><duration>1</duration></forward>
                <note><grace/><pitch><step>A</step><octave>4</octave></pitch><voice>2</voice><staff>1</staff></note>
                <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>2</voice><staff>1</staff></note>
              </measure></part>
            </score-partwise>
            """;
        const string mei = """
            <mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score>
              <scoreDef><staffGrp><staffDef n="1"/></staffGrp></scoreDef>
              <section><measure xml:id="m1" n="1"><staff n="1"><layer n="1">
                <note xml:id="p1"/><note xml:id="p2"/>
              </layer></staff></measure></section>
            </score></mdiv></body></music></mei>
            """;
        const string timemap = """
            [{"qstamp":0,"tstamp":0,"measureOn":"m1"},
             {"qstamp":0.4,"tstamp":200,"on":["p1"]},
             {"qstamp":0.6,"tstamp":300,"on":["p2"]}]
            """;
        var events = ScoreTimeline.Parse(timemap, mei, _ => 60, xml).ExpectedEvents(Hands.Both);
        Assert.Equal([0.0, 0.25], events.Select(e => e.Quarter));
        Assert.Equal(["p1", "p2"], events.Select(e => Assert.Single(e.NoteIds)));
    }

    /// <summary>A grace note of the principal's own pitch, then the principal (M0 #74).</summary>
    internal const string SamePitchGraceXml = """
        <score-partwise version="4.0">
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1"><measure number="1">
            <attributes><divisions>4</divisions><time><beats>2</beats><beat-type>4</beat-type></time><staves>1</staves></attributes>
            <note><grace steal-time-following="25"/><pitch><step>C</step><octave>4</octave></pitch><voice>1</voice><type>eighth</type><staff>1</staff></note>
            <note><pitch><step>C</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
            <note><pitch><step>D</step><octave>4</octave></pitch><duration>4</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
          </measure></part>
        </score-partwise>
        """;

    // M0 #74: a principal links to its own drawn note, never to a grace note of the same pitch played before it.
    [Fact]
    public void APrincipalNeverLinksToASamePitchGraceNote()
    {
        const string mei = """
            <mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score>
              <scoreDef><staffGrp><staffDef n="1"/></staffGrp></scoreDef>
              <section><measure xml:id="m1" n="1"><staff n="1"><layer n="1">
                <note xml:id="g" grace="acc"/><note xml:id="p"/><note xml:id="d"/>
              </layer></staff></measure></section>
            </score></mdiv></body></music></mei>
            """;
        const string timemap = """
            [{"qstamp":0,"tstamp":0,"measureOn":"m1","on":["g"]},
             {"qstamp":0.25,"tstamp":125,"on":["p"]},
             {"qstamp":1,"tstamp":500,"on":["d"]}]
            """;
        var events = ScoreTimeline.Parse(timemap, mei, id => id == "d" ? 62 : 60, SamePitchGraceXml).ExpectedEvents(Hands.Both);

        Assert.Equal([60], events[0].Pitches);
        Assert.Equal(["p"], events[0].NoteIds);
    }

    [Fact]
    public void CrossStaffAndShiftedNotesStillLink()
    {
        // Verovio writes a cross-staff note in its voice's staff with @staff (on the note or its chord), plays a principal
        // after its grace note later than the other hand's next note, and may space an irregular run slightly early.
        const string xml = """
            <score-partwise version="4.0">
              <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
              <part id="P1"><measure number="1">
                <attributes><divisions>4</divisions><staves>2</staves></attributes>
                <note><grace/><pitch><step>D</step><octave>5</octave></pitch><voice>1</voice><staff>1</staff></note>
                <note><pitch><step>C</step><octave>5</octave></pitch><duration>8</duration><voice>1</voice><staff>1</staff></note>
                <note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><staff>1</staff></note>
                <backup><duration>12</duration></backup>
                <note><pitch><step>G</step><octave>3</octave></pitch><duration>2</duration><voice>5</voice><staff>2</staff></note>
                <note><pitch><step>B</step><octave>3</octave></pitch><duration>10</duration><voice>5</voice><staff>2</staff></note>
              </measure></part>
            </score-partwise>
            """;
        const string mei = """
            <mei xmlns="http://www.music-encoding.org/ns/mei"><music><body><mdiv><score>
              <scoreDef><staffGrp><staffDef n="1"/><staffDef n="2"/></staffGrp></scoreDef>
              <section><measure xml:id="m1" n="1"><staff n="1"><layer n="1">
                <note xml:id="g" grace="acc"/><note xml:id="c"/><note xml:id="e"/>
                <chord staff="2"><note xml:id="low"/></chord><note xml:id="x" staff="2"/>
              </layer></staff><staff n="2"><layer n="5"/></staff></measure></section>
            </score></mdiv></body></music></mei>
            """;
        const string timemap = """
            [{"qstamp":0,"tstamp":0,"measureOn":"m1","on":["g","low"]},
             {"qstamp":0.5,"tstamp":250,"on":["x"]},
             {"qstamp":0.75,"tstamp":375,"on":["c"]},
             {"qstamp":1.99,"tstamp":995,"on":["e"]}]
            """;
        var pitch = new Dictionary<string, int> { ["g"] = 74, ["c"] = 72, ["e"] = 76, ["low"] = 55, ["x"] = 59 };
        var timeline = ScoreTimeline.Parse(timemap, mei, id => pitch[id], xml);
        Assert.Equal([["low", "c"], ["x"], ["e"]], timeline.ExpectedEvents(Hands.Both).Select(e => e.NoteIds));
        Assert.Equal([["c"], ["e"]], timeline.ExpectedEvents(Hands.Right).Select(e => e.NoteIds));
        Assert.Equal([["low"], ["x"]], timeline.ExpectedEvents(Hands.Left).Select(e => e.NoteIds));
    }
}
