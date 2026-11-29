using System.Globalization;
using System.Xml;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>An accidental the quick-fix editor can write.</summary>
public enum QuickAccidental
{
    Sharp,
    Flat,
    Natural,
}

/// <summary>A note (or rest) as the quick-fix editor sees it. <paramref name="Midi"/> is null for a rest.</summary>
public sealed record QuickNote(string Id, int? Midi, string Type, int Dots, int Staff, string MeasureNumber, bool InChord);

/// <summary>
/// A measure whose notes no longer add up to its time signature. Lengths are in quarter notes;
/// <paramref name="NoteIds"/> are its notes, to show where it is.
/// </summary>
public sealed record MeasureIssue(string PartId, string MeasureNumber, double Actual, double Expected, IReadOnlyList<string> NoteIds)
{
    public bool Overfull => Actual > Expected;
}

/// <summary>
/// Quick fixes for common OMR mistakes, made on the MusicXML itself (never on the drawn SVG): pitch, accidental,
/// duration, dot, note/rest, delete, insert, with undo and redo. Every note gets an <c>id</c> (existing ids are kept,
/// missing ones are added once), which Verovio keeps in its SVG, so a drawn note maps back to its MusicXML note.
/// </summary>
public sealed class QuickFixEditor
{
    /// <summary>MusicXML note types for keys 1–6: whole to 32nd.</summary>
    public static readonly string[] Types = ["whole", "half", "quarter", "eighth", "16th", "32nd"];

    private const int UndoLimit = 100;
    private static readonly string[] Steps = ["C", "D", "E", "F", "G", "A", "B"];
    private static readonly int[] StepSemitone = [0, 2, 4, 5, 7, 9, 11];
    // Sharps are added in this order of steps, flats in the reverse.
    private static readonly string[] SharpOrder = ["F", "C", "G", "D", "A", "E", "B"];
    private static readonly string[] NotForRests = ["accidental", "tie", "stem", "beam", "notehead", "lyric"];
    private static readonly string[] NotForInserts = ["tie", "beam", "notations", "lyric"];

    private XDocument _doc;
    private readonly List<string> _undo = [];
    private readonly List<string> _redo = [];
    private int _nextId;

    public QuickFixEditor(string musicXml)
    {
        _doc = Parse(musicXml);
        if (_doc.Root?.Name.LocalName != "score-partwise")
        {
            throw new FormatException("Quick fix needs a partwise MusicXML score.");
        }

        EnsureIds();
    }

    /// <summary>The edited score as MusicXML.</summary>
    public string Xml => Serialize(_doc);

    /// <summary>True once an edit was made since loading or <see cref="MarkSaved"/>.</summary>
    public bool Dirty { get; private set; }

    public bool CanUndo => _undo.Count > 0;

    public bool CanRedo => _redo.Count > 0;

    public void MarkSaved() => Dirty = false;

    /// <summary>Every note and rest id in score order (part by part, measure by measure, as written).</summary>
    public IReadOnlyList<string> NoteIds => [.. Notes().Select(n => (string)n.Attribute("id")!)];

    public QuickNote? Note(string id)
    {
        if (Find(id) is not { } note)
        {
            return null;
        }

        return new QuickNote(
            id,
            MidiOf(note),
            (string?)note.Element("type") ?? "",
            note.Elements("dot").Count(),
            StaffOf(note),
            (string?)note.Parent?.Attribute("number") ?? "",
            note.Element("chord") is not null);
    }

    /// <summary>Moves a note by <paramref name="semitones"/>, spelled for the key; false for a rest or a missing note.</summary>
    public bool Transpose(string id, int semitones)
    {
        if (Find(id) is not { } note || note.Element("pitch") is not { } pitch || semitones == 0)
        {
            return false;
        }

        var midi = MidiOf(note)!.Value + semitones;
        if (midi is < 0 or > 127)
        {
            return false;
        }

        return Edit(() =>
        {
            var fifths = FifthsAt(note);
            var (step, alter, octave) = Spell(midi, fifths, semitones > 0);
            SetPitch(note, pitch, step, alter, octave);
        });
    }

    /// <summary>Sets a sharp, flat or natural; the same accidental again clears it (back to the key's own pitch).</summary>
    public bool SetAccidental(string id, QuickAccidental accidental)
    {
        if (Find(id) is not { } note || note.Element("pitch") is not { } pitch)
        {
            return false;
        }

        var current = (string?)note.Element("accidental");
        var name = accidental switch { QuickAccidental.Sharp => "sharp", QuickAccidental.Flat => "flat", _ => "natural" };
        return Edit(() =>
        {
            var step = (string)pitch.Element("step")!;
            var octave = (int)pitch.Element("octave")!;
            if (current == name)
            {
                SetPitch(note, pitch, step, KeyAlter(step, FifthsAt(note)), octave);
                return;
            }

            var alter = accidental switch { QuickAccidental.Sharp => 1, QuickAccidental.Flat => -1, _ => 0 };
            SetPitch(note, pitch, step, alter, octave, force: name);
        });
    }

    /// <summary>Sets the duration by key: 1 whole … 6 32nd (the whole chord changes with it).</summary>
    public bool SetDuration(string id, int key)
    {
        if (key is < 1 or > 6 || Find(id) is not { } note)
        {
            return false;
        }

        return Edit(() =>
        {
            foreach (var n in Chord(note))
            {
                SetElement(n, "type", Types[key - 1]);
            }

            UpdateDurations(note);
        });
    }

    /// <summary>Adds a dot, or removes the dots when there are any.</summary>
    public bool ToggleDot(string id)
    {
        if (Find(id) is not { } note || note.Element("type") is null)
        {
            return false;
        }

        var dotted = note.Elements("dot").Any();
        return Edit(() =>
        {
            foreach (var n in Chord(note))
            {
                if (dotted)
                {
                    n.Elements("dot").Remove();
                }
                else
                {
                    InsertInOrder(n, new XElement("dot"));
                }
            }

            UpdateDurations(note);
        });
    }

    /// <summary>Turns a note (or its whole chord) into a rest, or a rest into a note at the pitch written before it.</summary>
    public bool ToggleRest(string id)
    {
        if (Find(id) is not { } note)
        {
            return false;
        }

        return Edit(() =>
        {
            if (note.Element("rest") is { } rest)
            {
                var (step, alter, octave) = PreviousPitch(note);
                rest.ReplaceWith(new XElement("pitch",
                    new XElement("step", step),
                    alter != 0 ? new XElement("alter", alter) : null,
                    new XElement("octave", octave)));
                note.Attribute("print-object")?.Remove();
                return;
            }

            var head = Chord(note)[0];
            foreach (var member in Chord(note).Skip(1))
            {
                member.Remove();
            }

            head.Element("pitch")!.ReplaceWith(new XElement("rest"));
            foreach (var name in NotForRests)
            {
                head.Elements(name).Remove();
            }

            head.Element("notations")?.Remove();
            if (head != note)
            {
                // Keep the selected note's id on the rest, so the selection stays on it.
                var keep = (string)note.Attribute("id")!;
                head.SetAttributeValue("id", keep);
            }
        });
    }

    /// <summary>Deletes a note and returns the id to select next (the following note, else the previous one).</summary>
    public string? Delete(string id)
    {
        if (Find(id) is not { } note)
        {
            return null;
        }

        var ids = NoteIds;
        var index = ids.ToList().IndexOf(id);
        var next = index + 1 < ids.Count ? ids[index + 1] : index > 0 ? ids[index - 1] : null;
        Edit(() =>
        {
            if (note.Element("chord") is null && Chord(note).Skip(1).FirstOrDefault() is { } member)
            {
                // The next chord member becomes the head and takes over the chord's place in time.
                member.Element("chord")!.Remove();
            }

            note.Remove();
        });
        return next;
    }

    /// <summary>Inserts a note after the selected one (after its whole chord): same pitch, duration, voice and staff. Returns its id.</summary>
    public string? Insert(string id)
    {
        if (Find(id) is not { } note)
        {
            return null;
        }

        var newId = NewId();
        Edit(() =>
        {
            var chord = Chord(note);
            var copy = new XElement(note);
            copy.SetAttributeValue("id", newId);
            copy.Element("chord")?.Remove();
            foreach (var name in NotForInserts)
            {
                copy.Elements(name).Remove();
            }

            chord[^1].AddAfterSelf(copy);
        });
        return newId;
    }

    public bool Undo() => Step(_undo, _redo);

    public bool Redo() => Step(_redo, _undo);

    /// <summary>
    /// Measures whose notes do not fill their time signature exactly (too many or too few). Measures marked
    /// <c>implicit="yes"</c>, a short first measure (a pickup) and then a short last measure are not flagged.
    /// </summary>
    public IReadOnlyList<MeasureIssue> CheckMeasures()
    {
        var issues = new List<MeasureIssue>();
        foreach (var part in _doc.Root!.Elements("part"))
        {
            var measures = part.Elements("measure").ToList();
            double divisions = 1;
            double? expected = null;
            var pickup = false;
            for (var i = 0; i < measures.Count; i++)
            {
                var measure = measures[i];
                foreach (var attributes in measure.Elements("attributes"))
                {
                    if ((string?)attributes.Element("divisions") is { } d && double.TryParse(d, NumberStyles.Float, CultureInfo.InvariantCulture, out var dv) && dv > 0)
                    {
                        divisions = dv;
                    }

                    if (attributes.Element("time") is { } time && Quarters(time) is { } q)
                    {
                        expected = q;
                    }
                }

                if (expected is not { } want || (string?)measure.Attribute("implicit") == "yes")
                {
                    continue;
                }

                var actual = Length(measure) / divisions;
                if (Math.Abs(actual - want) < 1e-6)
                {
                    continue;
                }

                if (actual < want && i == 0)
                {
                    pickup = true;
                    continue;
                }

                if (actual < want && pickup && i == measures.Count - 1)
                {
                    continue;
                }

                issues.Add(new MeasureIssue(
                    (string?)part.Attribute("id") ?? "",
                    (string?)measure.Attribute("number") ?? (i + 1).ToString(CultureInfo.InvariantCulture),
                    actual,
                    want,
                    [.. measure.Elements("note").Select(n => (string?)n.Attribute("id")).OfType<string>()]));
            }
        }

        return issues;
    }

    // A measure's length in divisions: the furthest its cursor reaches (notes advance it unless chord members or
    // grace notes; backup and forward move it).
    private static double Length(XElement measure)
    {
        double position = 0, end = 0;
        foreach (var e in measure.Elements())
        {
            var duration = (double?)e.Element("duration") ?? 0;
            switch (e.Name.LocalName)
            {
                case "note" when e.Element("chord") is null && e.Element("grace") is null:
                    position += duration;
                    break;
                case "backup":
                    position -= duration;
                    break;
                case "forward":
                    position += duration;
                    break;
                default:
                    break;
            }

            end = Math.Max(end, position);
        }

        return end;
    }

    // A time signature in quarter notes (beats may be "3+2"); null for senza-misura or nonsense.
    private static double? Quarters(XElement time)
    {
        double total = 0;
        var beats = time.Elements("beats").ToList();
        var types = time.Elements("beat-type").ToList();
        if (beats.Count == 0 || beats.Count != types.Count)
        {
            return null;
        }

        for (var i = 0; i < beats.Count; i++)
        {
            var parts = ((string)beats[i]).Split('+', StringSplitOptions.TrimEntries | StringSplitOptions.RemoveEmptyEntries);
            if (!double.TryParse((string)types[i], NumberStyles.Float, CultureInfo.InvariantCulture, out var type) || type <= 0)
            {
                return null;
            }

            foreach (var p in parts)
            {
                if (!double.TryParse(p, NumberStyles.Float, CultureInfo.InvariantCulture, out var b))
                {
                    return null;
                }

                total += b * 4 / type;
            }
        }

        return total;
    }

    private bool Edit(Action change)
    {
        var before = Serialize(_doc);
        change();
        _undo.Add(before);
        if (_undo.Count > UndoLimit)
        {
            _undo.RemoveAt(0);
        }

        _redo.Clear();
        Dirty = true;
        return true;
    }

    private bool Step(List<string> from, List<string> to)
    {
        if (from.Count == 0)
        {
            return false;
        }

        to.Add(Serialize(_doc));
        _doc = Parse(from[^1]);
        from.RemoveAt(from.Count - 1);
        Dirty = true;
        return true;
    }

    private IEnumerable<XElement> Notes() =>
        _doc.Root!.Elements("part").Elements("measure").Elements("note");

    private XElement? Find(string id) => Notes().FirstOrDefault(n => (string?)n.Attribute("id") == id);

    private void EnsureIds()
    {
        var used = new HashSet<string>(_doc.Descendants().Select(e => (string?)e.Attribute("id")).OfType<string>(), StringComparer.Ordinal);
        foreach (var note in Notes())
        {
            if (note.Attribute("id") is null)
            {
                string id;
                do
                {
                    id = $"pcn{++_nextId}";
                }
                while (!used.Add(id));
                note.SetAttributeValue("id", id);
            }
        }
    }

    private string NewId()
    {
        var used = new HashSet<string>(_doc.Descendants().Select(e => (string?)e.Attribute("id")).OfType<string>(), StringComparer.Ordinal);
        string id;
        do
        {
            id = $"pcn{++_nextId}";
        }
        while (used.Contains(id));
        return id;
    }

    // The chord a note belongs to: its head (no <chord/>) and the members written right after it.
    private static List<XElement> Chord(XElement note)
    {
        var head = note;
        while (head.Element("chord") is not null && head.ElementsBeforeSelf("note").LastOrDefault() is { } before)
        {
            head = before;
        }

        var chord = new List<XElement> { head };
        foreach (var next in head.ElementsAfterSelf())
        {
            if (next.Name.LocalName != "note" || next.Element("chord") is null)
            {
                break;
            }

            chord.Add(next);
        }

        return chord;
    }

    private static int? MidiOf(XElement note)
    {
        if (note.Element("pitch") is not { } pitch)
        {
            return null;
        }

        var step = Array.IndexOf(Steps, ((string?)pitch.Element("step"))?.Trim().ToUpperInvariant());
        var alter = (double?)pitch.Element("alter") ?? 0;
        var octave = (int?)pitch.Element("octave") ?? 4;
        return step < 0 ? null : ((octave + 1) * 12) + StepSemitone[step] + (int)Math.Round(alter);
    }

    private static int StaffOf(XElement note) => (int?)note.Element("staff") ?? 1;

    // The key's alteration of a step: +1 if the key sharpens it, -1 if it flattens it.
    private static int KeyAlter(string step, int fifths)
    {
        var index = Array.IndexOf(SharpOrder, step);
        return fifths > 0 && index < fifths ? 1 : fifths < 0 && index >= 7 + fifths ? -1 : 0;
    }

    // The key signature in force at a note (the latest <key><fifths> before it in its part).
    private static int FifthsAt(XElement note)
    {
        var measure = note.Parent!;
        var fifths = 0;
        foreach (var m in measure.Parent!.Elements("measure"))
        {
            foreach (var k in m.Elements("attributes").Elements("key").Elements("fifths"))
            {
                if (m != measure || k.Parent!.Parent!.IsBefore(note))
                {
                    fifths = (int?)k ?? 0;
                }
            }

            if (m == measure)
            {
                break;
            }
        }

        return fifths;
    }

    // Spells a MIDI pitch: a step of the key, else a natural step, else a sharp (sharp keys, or going up in C) or a flat.
    private static (string Step, int Alter, int Octave) Spell(int midi, int fifths, bool up)
    {
        var pc = midi % 12;
        var octave = (midi / 12) - 1;
        for (var s = 0; s < 7; s++)
        {
            var alter = KeyAlter(Steps[s], fifths);
            if (((StepSemitone[s] + alter + 12) % 12) == pc)
            {
                return Fix(s, alter);
            }
        }

        if (Array.IndexOf(StepSemitone, pc) is >= 0 and var natural)
        {
            return Fix(natural, 0);
        }

        var alterBy = fifths < 0 || (fifths == 0 && !up) ? -1 : 1;
        return Fix(Array.IndexOf(StepSemitone, (pc - alterBy + 12) % 12), alterBy);

        // B# and Cb belong to the octave of their written step, not of their sound.
        (string, int, int) Fix(int s, int alter) => (Steps[s], alter, octave + (StepSemitone[s] + alter > 11 ? -1 : StepSemitone[s] + alter < 0 ? 1 : 0));
    }

    // Writes a pitch and the accidental it needs in its measure: the alteration in force for that step and octave
    // (an earlier accidental in the measure, else the key) needs none; <paramref name="force"/> always shows one.
    private static void SetPitch(XElement note, XElement pitch, string step, int alter, int octave, string? force = null)
    {
        pitch.RemoveNodes();
        pitch.Add(new XElement("step", step));
        if (alter != 0)
        {
            pitch.Add(new XElement("alter", alter));
        }

        pitch.Add(new XElement("octave", octave));

        var inForce = KeyAlter(step, FifthsAt(note));
        foreach (var before in note.ElementsBeforeSelf("note"))
        {
            if (before.Element("pitch") is { } p && (string?)p.Element("step") == step && (int?)p.Element("octave") == octave)
            {
                inForce = (int)Math.Round((double?)p.Element("alter") ?? 0);
            }
        }

        var shown = force ?? (alter == inForce ? null : alter switch { 1 => "sharp", -1 => "flat", 2 => "double-sharp", -2 => "flat-flat", _ => "natural" });
        note.Elements("accidental").Remove();
        if (shown is not null)
        {
            InsertInOrder(note, new XElement("accidental", shown));
        }
    }

    // Recomputes <duration> for a chord from its type, dots and tuplet ratio; when that is not a whole number of
    // divisions, the part's divisions (and every duration in it) are scaled up until it is.
    private static void UpdateDurations(XElement note)
    {
        var chord = Chord(note);
        var head = chord[0];
        var part = head.Parent!.Parent!;
        var (num, den) = QuarterLength(head);
        var top = num * (long)Math.Round(DivisionsAt(head));
        var factor = den / Gcd(top, den);
        if (factor > 1)
        {
            foreach (var d in part.Descendants("divisions").Concat(part.Descendants("duration")))
            {
                d.Value = ((long)Math.Round(double.Parse(d.Value, CultureInfo.InvariantCulture) * factor)).ToString(CultureInfo.InvariantCulture);
            }
        }

        var value = top * factor / den;
        foreach (var n in chord)
        {
            SetElement(n, "duration", value.ToString(CultureInfo.InvariantCulture));
        }
    }

    private static long Gcd(long a, long b) => b == 0 ? Math.Abs(a) : Gcd(b, a % b);
    private static double DivisionsAt(XElement note)
    {
        var measure = note.Parent!;
        double divisions = 1;
        foreach (var m in measure.Parent!.Elements("measure"))
        {
            foreach (var d in m.Elements("attributes").Elements("divisions"))
            {
                if (m != measure || d.Parent!.IsBefore(note))
                {
                    divisions = double.Parse(d.Value, CultureInfo.InvariantCulture);
                }
            }

            if (m == measure)
            {
                break;
            }
        }

        return divisions;
    }

    // A note's length in quarter notes as a fraction: type, dots, tuplet ratio.
    private static (long Num, long Den) QuarterLength(XElement note)
    {
        var index = Math.Max(0, Array.IndexOf(Types, (string?)note.Element("type")));
        long num = 4, den = 1L << index;
        var dots = note.Elements("dot").Count();
        num *= (1L << (dots + 1)) - 1;
        den *= 1L << dots;
        if (note.Element("time-modification") is { } tm && (long?)tm.Element("actual-notes") is > 0 and { } actual && (long?)tm.Element("normal-notes") is > 0 and { } normal)
        {
            num *= normal;
            den *= actual;
        }

        var g = Gcd(num, den);
        return (num / g, den / g);
    }
    // The pitch for a rest turned back into a note: the last note written before it on its staff, else B4/D3.
    private static (string Step, int Alter, int Octave) PreviousPitch(XElement rest)
    {
        var staff = StaffOf(rest);
        var notes = rest.Parent!.Parent!.Elements("measure").Elements("note").TakeWhile(n => n != rest);
        if (notes.LastOrDefault(n => n.Element("pitch") is not null && StaffOf(n) == staff)?.Element("pitch") is { } p)
        {
            return ((string)p.Element("step")!, (int)Math.Round((double?)p.Element("alter") ?? 0), (int)p.Element("octave")!);
        }

        return staff >= 2 ? ("D", 0, 3) : ("B", 0, 4);
    }

    private static void SetElement(XElement note, string name, string value)
    {
        if (note.Element(name) is { } e)
        {
            e.Value = value;
        }
        else
        {
            InsertInOrder(note, new XElement(name, value));
        }
    }

    // MusicXML's <note> child order (the elements quick fix writes are placed among these).
    private static readonly string[] NoteOrder =
        ["grace", "cue", "chord", "pitch", "unpitched", "rest", "duration", "tie", "instrument", "footnote", "level", "voice", "type", "dot", "accidental", "time-modification", "stem", "notehead", "notehead-text", "staff", "beam", "notations", "lyric", "play", "listen"];

    private static void InsertInOrder(XElement note, XElement child)
    {
        var rank = Array.IndexOf(NoteOrder, child.Name.LocalName);
        var after = note.Elements().LastOrDefault(e => Array.IndexOf(NoteOrder, e.Name.LocalName) is var r && r >= 0 && r <= rank);
        if (after is not null)
        {
            after.AddAfterSelf(child);
        }
        else
        {
            note.AddFirst(child);
        }
    }

    private static XDocument Parse(string xml)
    {
        using var reader = XmlReader.Create(new StringReader(xml), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null, IgnoreWhitespace = true });
        return XDocument.Load(reader);
    }

    private static string Serialize(XDocument doc)
    {
        var declaration = doc.Declaration?.ToString() ?? "<?xml version=\"1.0\" encoding=\"UTF-8\"?>";
        return declaration + "\n" + doc.Root!.ToString();
    }
}
