using System.Xml.Linq;
using PianoCoach.Score;
using Xunit;

namespace PianoCoach.Tests;

public class QuickFixTests
{
    // 4/4, divisions 1, key of G (one sharp). Measure 1: C4 E4 (with a G4 chord member) F#4 rest; measure 2: whole C5.
    private const string Score = """
        <?xml version="1.0" encoding="UTF-8"?>
        <score-partwise version="4.0">
          <part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
          <part id="P1">
            <measure number="1">
              <attributes><divisions>1</divisions><key><fifths>1</fifths></key><time><beats>4</beats><beat-type>4</beat-type></time></attributes>
              <note id="c"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
              <note id="e"><pitch><step>E</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
              <note><chord/><pitch><step>G</step><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
              <note id="f"><pitch><step>F</step><alter>1</alter><octave>4</octave></pitch><duration>1</duration><voice>1</voice><type>quarter</type></note>
              <note id="r"><rest/><duration>1</duration><voice>1</voice><type>quarter</type></note>
            </measure>
            <measure number="2">
              <note id="w"><pitch><step>C</step><octave>5</octave></pitch><duration>4</duration><voice>1</voice><type>whole</type></note>
            </measure>
          </part>
        </score-partwise>
        """;

    private static XElement N(QuickFixEditor editor, string id) =>
        XDocument.Parse(editor.Xml).Descendants("note").Single(n => (string?)n.Attribute("id") == id);

    [Fact]
    public void KeepsExistingIdsAndGivesEveryOtherNoteOne()
    {
        var editor = new QuickFixEditor(Score);
        var ids = editor.NoteIds;

        Assert.Equal(6, ids.Count);
        Assert.Equal(["c", "e"], ids.Take(2));
        Assert.StartsWith("pcn", ids[2]);
        Assert.Equal(ids, new QuickFixEditor(editor.Xml).NoteIds); // saved ids are stable
        Assert.False(editor.Dirty);
    }

    [Fact]
    public void TransposesBySemitoneAndOctaveSpelledForTheKey()
    {
        var editor = new QuickFixEditor(Score);

        Assert.True(editor.Transpose("e", 1)); // E -> F, which needs a natural in G major
        Assert.Equal("natural", (string?)N(editor, "e").Element("accidental"));
        Assert.True(editor.Transpose("e", 1)); // F -> F#, the key's own F: no accidental
        Assert.Equal(66, editor.Note("e")!.Midi);
        Assert.Equal("F", (string?)N(editor, "e").Element("pitch")!.Element("step"));
        Assert.Null(N(editor, "e").Element("accidental"));

        Assert.True(editor.Transpose("e", -2)); // back to E
        Assert.Equal(64, editor.Note("e")!.Midi);
        Assert.True(editor.Transpose("c", 1)); // C -> C#, shown
        Assert.Equal("sharp", (string?)N(editor, "c").Element("accidental"));
        Assert.True(editor.Transpose("c", 12));
        Assert.Equal(73, editor.Note("c")!.Midi);
        Assert.False(editor.Transpose("r", 1)); // a rest has no pitch
    }

    [Fact]
    public void NoteFNeedsANaturalInGMajor()
    {
        var editor = new QuickFixEditor(Score);

        Assert.True(editor.Transpose("f", -1));
        Assert.Equal(65, editor.Note("f")!.Midi);
        Assert.Equal("natural", (string?)N(editor, "f").Element("accidental"));
    }

    [Fact]
    public void SetsAndClearsAccidentals()
    {
        var editor = new QuickFixEditor(Score);

        Assert.True(editor.SetAccidental("c", QuickAccidental.Flat));
        Assert.Equal(59, editor.Note("c")!.Midi);
        Assert.Equal("flat", (string?)N(editor, "c").Element("accidental"));
        Assert.True(editor.SetAccidental("c", QuickAccidental.Flat)); // again: cleared
        Assert.Equal(60, editor.Note("c")!.Midi);
        Assert.Null(N(editor, "c").Element("accidental"));

        Assert.True(editor.SetAccidental("f", QuickAccidental.Natural));
        Assert.Equal(65, editor.Note("f")!.Midi);
        Assert.True(editor.SetAccidental("f", QuickAccidental.Natural)); // cleared: back to the key's F#
        Assert.Equal(66, editor.Note("f")!.Midi);
    }

    [Fact]
    public void DurationChangesTheWholeChordAndRescalesDivisions()
    {
        var editor = new QuickFixEditor(Score);
        var member = editor.NoteIds[2];

        Assert.True(editor.SetDuration("e", 2));
        Assert.Equal("half", editor.Note(member)!.Type);
        Assert.Equal("2", (string?)N(editor, member).Element("duration"));

        Assert.True(editor.SetDuration("c", 5)); // a 16th needs 4 divisions per quarter
        var doc = XDocument.Parse(editor.Xml);
        Assert.Equal("4", (string?)doc.Descendants("divisions").Single());
        Assert.Equal("1", (string?)N(editor, "c").Element("duration"));
        Assert.Equal("8", (string?)N(editor, "e").Element("duration"));
        Assert.Equal("16", (string?)N(editor, "w").Element("duration"));
        Assert.False(editor.SetDuration("c", 7));
    }

    [Fact]
    public void TogglesADot()
    {
        var editor = new QuickFixEditor(Score);

        Assert.True(editor.ToggleDot("c"));
        Assert.Equal(1, editor.Note("c")!.Dots);
        Assert.Equal("3", (string?)N(editor, "c").Element("duration"));
        Assert.Equal("2", (string?)XDocument.Parse(editor.Xml).Descendants("divisions").Single());
        // <dot> goes after <type>, as MusicXML orders them.
        Assert.Equal("dot", N(editor, "c").Element("type")!.ElementsAfterSelf().First().Name.LocalName);

        Assert.True(editor.ToggleDot("c"));
        Assert.Equal(0, editor.Note("c")!.Dots);
    }

    [Fact]
    public void TurnsAChordIntoOneRestAndARestBackIntoANote()
    {
        var editor = new QuickFixEditor(Score);

        Assert.True(editor.ToggleRest("e"));
        Assert.Null(editor.Note("e")!.Midi);
        Assert.Equal(5, editor.NoteIds.Count); // the chord member went with it

        Assert.True(editor.ToggleRest("r"));
        Assert.Equal(66, editor.Note("r")!.Midi); // the pitch before it: F#4
    }

    [Fact]
    public void DeletesAndInsertsNotes()
    {
        var editor = new QuickFixEditor(Score);
        var member = editor.NoteIds[2];

        Assert.Equal(member, editor.Delete("e")); // the chord member becomes the head
        Assert.False(editor.Note(member)!.InChord);
        Assert.Empty(editor.CheckMeasures());

        var added = editor.Insert("c");
        Assert.NotNull(added);
        Assert.Equal(["c", added], editor.NoteIds.Take(2));
        Assert.Equal(60, editor.Note(added!)!.Midi);
        Assert.Equal("quarter", editor.Note(added)!.Type);
        Assert.Equal("1", Assert.Single(editor.CheckMeasures()).MeasureNumber);
    }

    [Fact]
    public void UndoesAndRedoes()
    {
        var editor = new QuickFixEditor(Score);
        var original = editor.Xml;

        editor.Transpose("c", 2);
        editor.Delete("w");
        var edited = editor.Xml;
        Assert.True(editor.Undo());
        Assert.True(editor.Undo());
        Assert.False(editor.Undo());
        Assert.Equal(original, editor.Xml);
        Assert.True(editor.Redo());
        Assert.True(editor.Redo());
        Assert.False(editor.Redo());
        Assert.Equal(edited, editor.Xml);

        editor.Undo();
        editor.ToggleDot("c");
        Assert.False(editor.CanRedo); // a new edit drops what was undone
    }

    [Fact]
    public void FlagsMeasuresThatNoLongerMatchTheTimeSignature()
    {
        var editor = new QuickFixEditor(Score);
        Assert.Empty(editor.CheckMeasures());

        editor.SetDuration("c", 2); // 5 quarters in 4/4
        var over = Assert.Single(editor.CheckMeasures());
        Assert.Equal(("P1", "1", 5.0, 4.0, true), (over.PartId, over.MeasureNumber, over.Actual, over.Expected, over.Overfull));
        Assert.Contains("c", over.NoteIds);

        editor.Undo();
        editor.SetDuration("w", 2); // a half note in a 4/4 measure: short (it is not the first, so not a pickup)
        var shortMeasure = Assert.Single(editor.CheckMeasures());
        Assert.Equal(("2", 2.0, false), (shortMeasure.MeasureNumber, shortMeasure.Actual, shortMeasure.Overfull));
    }

    [Fact]
    public void ToleratesPickupsImplicitMeasuresAndVoicesWithBackup()
    {
        var xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"/></part-list><part id="P1">
              <measure number="0"><attributes><divisions>2</divisions><time><beats>3</beats><beat-type>4</beat-type></time></attributes>
                <note><pitch><step>G</step><octave>4</octave></pitch><duration>2</duration><type>quarter</type></note></measure>
              <measure number="1">
                <note><pitch><step>C</step><octave>5</octave></pitch><duration>6</duration><voice>1</voice><type>half</type><dot/></note>
                <backup><duration>6</duration></backup>
                <note><pitch><step>C</step><octave>3</octave></pitch><duration>6</duration><voice>2</voice><staff>2</staff><type>half</type><dot/></note></measure>
              <measure number="X1" implicit="yes"><note><rest/><duration>2</duration></note></measure>
              <measure number="2"><note><pitch><step>E</step><octave>5</octave></pitch><duration>4</duration><type>half</type></note></measure>
            </part></score-partwise>
            """;

        Assert.Empty(new QuickFixEditor(xml).CheckMeasures());
    }

    [Fact]
    public void DurationsInTupletsRescaleByThree()
    {
        var xml = """
            <score-partwise version="4.0"><part-list><score-part id="P1"/></part-list><part id="P1">
              <measure number="1"><attributes><divisions>1</divisions><time><beats>1</beats><beat-type>4</beat-type></time></attributes>
                <note id="a"><pitch><step>C</step><octave>4</octave></pitch><duration>1</duration><type>quarter</type></note></measure>
            </part></score-partwise>
            """;
        var editor = new QuickFixEditor(xml);
        var doc = XDocument.Parse(editor.Xml);

        // Mark it as a triplet eighth (3 in the time of 2), then set its duration.
        var note = doc.Descendants("note").Single();
        note.Add(new XElement("time-modification", new XElement("actual-notes", 3), new XElement("normal-notes", 2)));
        editor = new QuickFixEditor(doc.ToString());
        editor.SetDuration("a", 4);

        Assert.Equal("3", (string?)XDocument.Parse(editor.Xml).Descendants("divisions").Single());
        Assert.Equal("1", (string?)N(editor, "a").Element("duration"));
    }

    [Fact]
    public void PagesLocateNoteHeadsAndRestsForClicking()
    {
        // A 1000-unit page; heads at scale 0.5 (em 500, so the centre is 75 to the right of the origin).
        const string svg = """
            <svg width="100px" height="100px" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
              <svg viewBox="0 0 1000 1000"><g class="system" transform="translate(0, 100)">
                <g id="n1" class="note"><g class="accid"><use xlink:href="#E262" transform="translate(10, 200) scale(0.5, 0.5)"/></g>
                  <g class="notehead"><use xlink:href="#E0A4" transform="translate(100, 200) scale(0.5, 0.5)"/></g></g>
                <g id="r1" class="rest"><use xlink:href="#E4E5" transform="translate(400, 300) scale(0.5, 0.5)"/></g>
              </g></svg>
            </svg>
            """;

        var heads = SvgForDirect2D.Normalize(svg).Heads!;

        Assert.Equal([("n1", 0.175, 0.3), ("r1", 0.475, 0.4)], heads.Select(h => (h.Id, Math.Round(h.X, 3), Math.Round(h.Y, 3))));
    }

    [Fact]
    public void RejectsScoresThatAreNotPartwise() =>
        Assert.Throws<FormatException>(() => new QuickFixEditor("<score-timewise/>"));
}
