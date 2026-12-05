using System.Globalization;
using System.Xml;
using System.Xml.Linq;

namespace PianoCoach.Score;

public enum FingerHand
{
    Right,
    Left,
}

/// <summary>Which finger numbers the score shows. The user's marks and the score's own fingering show unless it is off.</summary>
public enum FingeringDisplay
{
    Off,

    /// <summary>Suggestions only where the hand needs one: a hand's first note, after a rest, and where its position changes.</summary>
    KeyNotes,

    /// <summary>A suggestion on every note that has none of its own.</summary>
    All,
}

/// <summary>A suggested finger (docs/fingering.md) for the note at <see cref="Index"/> among all the score's notes; <see cref="Outer"/> on the one note of its chord a key note shows.</summary>
public readonly record struct SuggestedFinger(int Index, string Pitch, FingerHand Hand, int Finger, bool Outer);

/// <summary>The user's own finger for a note, kept with its pitch; <see cref="Finger"/> 0 shows no finger there.</summary>
public readonly record struct FingerMark(string Pitch, int Finger);

/// <summary>
/// Finger numbers on the score (docs/fingering.md): the user's markings, else the score's own fingering, else a
/// suggestion from simple deterministic rules. Guidance only; nothing is graded.
/// </summary>
public static class Fingering
{
    /// <summary>The colour of a suggested finger, lighter than the score's black.</summary>
    public const string SuggestionColor = "#8C8C8C";

    private const string Steps = "CDEFGAB";
    private static readonly int[] RisingCycle = [1, 2, 3, 1, 2, 3, 4];

    /// <summary>The suggested finger of every note that gets one, in note order.</summary>
    public static IReadOnlyList<SuggestedFinger> Suggest(string musicXml)
    {
        var doc = Parse(musicXml);
        return [.. Analyse(doc).Where(n => n.Suggested > 0).Select(n => new SuggestedFinger(n.Index, n.Pitch, n.Hand, n.Suggested, n.Outer))];
    }

    /// <summary>
    /// The score to draw: every note has an id (so a clicked note maps back to its index), and unless
    /// <paramref name="display"/> is off each pitched note carries its finger: the user's mark (by note index, if the pitch
    /// still matches), else the score's own, else a suggestion in <see cref="SuggestionColor"/> (with
    /// <see cref="FingeringDisplay.KeyNotes"/> only on key notes, one per chord). Right-hand fingers are placed above,
    /// left-hand ones below; a note never carries more than one. When off, no fingering is left.
    /// </summary>
    public static string Decorate(string musicXml, IReadOnlyDictionary<int, FingerMark>? marks, FingeringDisplay display)
    {
        var doc = Parse(musicXml);
        EnsureIds(doc);
        foreach (var n in Analyse(doc))
        {
            var own = n.Note.Descendants("fingering").Select(f => ScoreFinger(f.Value)).FirstOrDefault(f => f > 0);
            foreach (var f in n.Note.Descendants("fingering").ToList())
            {
                var technical = f.Parent!;
                f.Remove();
                if (!technical.HasElements)
                {
                    var notations = technical.Parent!;
                    technical.Remove();
                    if (!notations.HasElements)
                    {
                        notations.Remove();
                    }
                }
            }

            if (display == FingeringDisplay.Off)
            {
                continue;
            }

            var (finger, suggested) = marks is not null && marks.TryGetValue(n.Index, out var mark) && mark.Pitch == n.Pitch
                ? (mark.Finger, false)
                : own > 0 ? (own, false) : (n.Suggested, true);
            if (finger is >= 1 and <= 5 && (!suggested || display == FingeringDisplay.All || n.Key))
            {
                AddFingering(n.Note, finger, n.Hand, suggested);
            }
        }

        var declaration = doc.Declaration?.ToString() ?? "<?xml version=\"1.0\" encoding=\"UTF-8\"?>";
        return declaration + "\n" + doc.Root!.ToString(SaveOptions.DisableFormatting);
    }

    /// <summary>
    /// The index and pitch of the pitched note with <paramref name="id"/> in a decorated score, and the finger shown on it
    /// (null for none), or null when there is no such note.
    /// </summary>
    public static (int Index, string Pitch, int? Shown)? NoteOf(string decoratedXml, string id)
    {
        var doc = Parse(decoratedXml);
        var i = 0;
        foreach (var note in doc.Root!.Descendants("note"))
        {
            if ((string?)note.Attribute("id") == id)
            {
                var shown = int.TryParse(note.Descendants("fingering").FirstOrDefault()?.Value.Trim(), NumberStyles.None, CultureInfo.InvariantCulture, out var f) ? f : (int?)null;
                return note.Element("pitch") is { } pitch ? (i, PitchName(pitch), shown) : null;
            }

            i++;
        }

        return null;
    }

    private sealed record NoteInfo(XElement Note, int Index, string Pitch, FingerHand Hand, int Diatonic, int Midi, bool Fingerable)
    {
        public int Suggested { get; set; }

        /// <summary>The one note of its chord that shows a suggestion in <see cref="FingeringDisplay.KeyNotes"/>.</summary>
        public bool Key { get; set; }

        /// <summary>The outer note of its event: the one a key note there would mark.</summary>
        public bool Outer { get; set; }
    }

    // Every pitched note with its index, pitch and hand; the fingerable ones get their suggestion.
    private static List<NoteInfo> Analyse(XDocument doc)
    {
        var root = doc.Root ?? throw new FormatException("Empty MusicXML.");
        var index = new Dictionary<XElement, int>();
        foreach (var note in root.Descendants("note"))
        {
            index[note] = index.Count;
        }

        var all = new List<NoteInfo>();
        foreach (var part in root.Elements("part"))
        {
            var staves = part.Descendants("staves").Select(s => int.TryParse(s.Value, out var v) ? v : 1).DefaultIfEmpty(1).Max();
            var clefF = false;
            var events = new Dictionary<FingerHand, SortedDictionary<long, List<NoteInfo>>>
            {
                [FingerHand.Right] = [],
                [FingerHand.Left] = [],
            };
            var ends = new Dictionary<FingerHand, List<(long Onset, long End)>>
            {
                [FingerHand.Right] = [],
                [FingerHand.Left] = [],
            };
            long furthest = 0;
            foreach (var measure in part.Elements("measure"))
            {
                long start = furthest, pos = 0, last = start;
                foreach (var el in measure.Elements())
                {
                    switch (el.Name.LocalName)
                    {
                        case "attributes":
                            foreach (var clef in el.Elements("clef").Where(c => ((string?)c.Attribute("number") ?? "1") == "1"))
                            {
                                clefF = (string?)clef.Element("sign") == "F";
                            }

                            break;
                        case "backup":
                            pos -= Duration(el);
                            break;
                        case "forward":
                            pos += Duration(el);
                            furthest = Math.Max(furthest, start + pos);
                            break;
                        case "note":
                            long onset;
                            if (el.Element("chord") is not null)
                            {
                                onset = last;
                            }
                            else
                            {
                                onset = last = start + pos;
                                if (el.Element("grace") is null)
                                {
                                    pos += Duration(el);
                                }
                            }

                            furthest = Math.Max(furthest, start + pos);
                            if (el.Element("pitch") is not { } pitch)
                            {
                                break;
                            }

                            var hand = staves >= 2
                                ? ((string?)el.Element("staff") ?? "1").Trim() == "1" ? FingerHand.Right : FingerHand.Left
                                : clefF ? FingerHand.Left : FingerHand.Right;
                            var info = new NoteInfo(el, index[el], PitchName(pitch), hand, Diatonic(pitch), Midi(pitch), IsFingerable(el));
                            all.Add(info);
                            if (el.Element("grace") is null && el.Element("cue") is null)
                            {
                                ends[hand].Add((onset, onset + Duration(el)));
                            }
                            if (info.Fingerable)
                            {
                                var byOnset = events[hand];
                                if (!byOnset.TryGetValue(onset, out var list))
                                {
                                    byOnset[onset] = list = [];
                                }

                                list.Add(info);
                            }

                            break;
                    }
                }
            }

            foreach (var (hand, byOnset) in events)
            {
                var sign = hand == FingerHand.Left ? -1 : 1;
                SuggestHand(sign, byOnset.Values);
                MarkKeyNotes(sign, byOnset, ends[hand]);
            }
        }

        all.Sort((a, b) => a.Index.CompareTo(b.Index));
        return all;
    }

    // docs/fingering.md, Key notes. Over a hand's events that have a suggestion: its first, one where a slur starts, the first
    // after a rest (nothing of the hand sounding; rests, grace and cue notes are silent) and where the thumb position changes
    // (a thumb under, a crossover, a shift). One note per event: the top of the right hand, the bottom of the left; of notes on
    // the same letter (C4 and C#4) the higher MIDI pitch in the right hand, the lower in the left.
    private static void MarkKeyNotes(int sign, SortedDictionary<long, List<NoteInfo>> byOnset, List<(long Onset, long End)> notes)
    {
        notes.Sort((a, b) => a.Onset.CompareTo(b.Onset));
        var next = 0;
        long sounding = long.MinValue;
        int? thumb = null;
        foreach (var (onset, ev) in byOnset)
        {
            for (; next < notes.Count && notes[next].Onset < onset; next++)
            {
                sounding = Math.Max(sounding, notes[next].End);
            }

            var suggested = ev.Where(n => n.Suggested > 0).ToList();
            if (suggested.Count == 0)
            {
                continue;
            }

            var thumbEnd = suggested.MinBy(n => sign * n.Diatonic)!;
            var position = (sign * thumbEnd.Diatonic) - (thumbEnd.Suggested - 1);
            var slur = ev.Any(n => n.Note.Element("notations")?.Elements("slur").Any(s => (string?)s.Attribute("type") == "start") == true);
            var outer = suggested.MaxBy(n => (sign * n.Diatonic, sign * n.Midi))!;
            outer.Outer = true;
            if (thumb is null || slur || sounding < onset || position != thumb)
            {
                outer.Key = true;
            }

            thumb = position;
        }
    }

    private static void SuggestHand(int sign, IEnumerable<List<NoteInfo>> events)
    {
        var segment = new List<List<NoteInfo>>();
        void Flush()
        {
            var fingers = Segment([.. segment.Select(ev => sign * ev[0].Diatonic)]);
            for (var i = 0; i < segment.Count; i++)
            {
                segment[i].ForEach(n => n.Suggested = fingers[i]);
            }

            segment.Clear();
        }

        foreach (var ev in events)
        {
            var ds = ev.Select(n => sign * n.Diatonic).ToList();
            if (ds.Distinct().Count() == 1)
            {
                segment.Add(ev);
                continue;
            }

            Flush();
            if (Chord(ds) is { } fingers)
            {
                for (var i = 0; i < ev.Count; i++)
                {
                    ev[i].Suggested = fingers[ds[i]];
                }
            }
        }

        Flush();
    }

    private static Dictionary<int, int>? Chord(List<int> ds)
    {
        var distinct = ds.Distinct().Order().ToList();
        if (distinct.Count > 5)
        {
            return null;
        }

        int d0 = distinct[0], s = distinct[^1] - distinct[0], prev = 0;
        var result = new Dictionary<int, int>();
        for (var i = 0; i < distinct.Count; i++)
        {
            var d = distinct[i];
            var f = s <= 4 ? 1 + (d - d0) : 1 + (((8 * (d - d0)) + s) / (2 * s));
            f = Math.Min(Math.Max(f, prev + 1), 5 - (distinct.Count - 1 - i));
            result[d] = prev = f;
        }

        return result;
    }

    private static int[] Rising(int n)
    {
        var fingers = Enumerable.Range(0, n).Select(i => RisingCycle[i % 7]).ToArray();
        if (n >= 2 && fingers[^1] == 1 && fingers[^2] is 3 or 4)
        {
            fingers[^1] = fingers[^2] + 1;
        }

        return fingers;
    }

    // One melodic segment of single-pitch events (mirrored diatonic numbers): scale runs, then hand positions.
    private static int[] Segment(int[] ds)
    {
        var n = ds.Length;
        var fingers = new int[n];
        var inRun = new bool[n];
        var i = 0;
        while (i < n - 1)
        {
            var step = ds[i + 1] - ds[i];
            var j = i + 1;
            if (step is 1 or -1)
            {
                while (j + 1 < n && ds[j + 1] - ds[j] == step)
                {
                    j++;
                }
            }

            if (step is 1 or -1 && j - i + 1 >= 6)
            {
                var run = Rising(j - i + 1);
                if (step == -1)
                {
                    Array.Reverse(run);
                }

                run.CopyTo(fingers, i);
                Array.Fill(inRun, true, i, j - i + 1);
                i = j + 1;
            }
            else
            {
                i++;
            }
        }

        int? thumb = null;
        for (i = 0; i < n; i++)
        {
            if (inRun[i])
            {
                thumb = i + 1 == n || !inRun[i + 1] ? ds[i] - (fingers[i] - 1) : null;
                continue;
            }

            if (thumb is not { } t || ds[i] < t || ds[i] > t + 4)
            {
                int lo = ds[i], hi = ds[i];
                for (var k = i + 1; k < n && !inRun[k] && Math.Max(hi, ds[k]) - Math.Min(lo, ds[k]) <= 4; k++)
                {
                    lo = Math.Min(lo, ds[k]);
                    hi = Math.Max(hi, ds[k]);
                }

                thumb = lo;
            }

            fingers[i] = 1 + ds[i] - thumb.Value;
        }

        return fingers;
    }

    private static bool IsFingerable(XElement note)
    {
        if (note.Element("pitch") is null || note.Element("grace") is not null || note.Element("cue") is not null)
        {
            return false;
        }

        var ties = note.Elements("tie").Select(t => (string?)t.Attribute("type")).ToHashSet();
        return !(ties.Contains("stop") && !ties.Contains("start"));
    }

    private static long Duration(XElement el) => long.TryParse(el.Element("duration")?.Value, NumberStyles.Integer, CultureInfo.InvariantCulture, out var d) ? d : 0;

    private static int Midi(XElement pitch) =>
        ((int.Parse(pitch.Element("octave")!.Value, CultureInfo.InvariantCulture) + 1) * 12)
        + Semitones[Steps.IndexOf(pitch.Element("step")!.Value.Trim(), StringComparison.Ordinal)]
        + (int)Math.Round(double.TryParse(pitch.Element("alter")?.Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var a) ? a : 0);

    private static readonly int[] Semitones = [0, 2, 4, 5, 7, 9, 11];

    private static int Diatonic(XElement pitch) =>
        (int.Parse(pitch.Element("octave")!.Value, CultureInfo.InvariantCulture) * 7) + Steps.IndexOf(pitch.Element("step")!.Value.Trim(), StringComparison.Ordinal);

    /// <summary>A pitch as in docs/fingering.md: step, then # or b per alter, then octave (C4, F#4, Bb3).</summary>
    public static string PitchName(XElement pitch)
    {
        ArgumentNullException.ThrowIfNull(pitch);
        var alter = (int)Math.Round(double.TryParse(pitch.Element("alter")?.Value, NumberStyles.Float, CultureInfo.InvariantCulture, out var a) ? a : 0);
        var accidental = alter > 0 ? new string('#', alter) : new string('b', -alter);
        return $"{pitch.Element("step")?.Value.Trim()}{accidental}{pitch.Element("octave")?.Value.Trim()}";
    }

    // The first finger 1–5 written in a MusicXML <fingering> ("1", "2-1" for a substitution), or 0.
    private static int ScoreFinger(string text) =>
        text.Trim() is [var c, ..] && c is >= '1' and <= '5' ? c - '0' : 0;

    private static void AddFingering(XElement note, int finger, FingerHand hand, bool suggested)
    {
        var fingering = new XElement("fingering", new XAttribute("placement", hand == FingerHand.Right ? "above" : "below"), finger.ToString(CultureInfo.InvariantCulture));
        if (suggested)
        {
            fingering.SetAttributeValue("color", SuggestionColor);
        }

        if (note.Element("notations") is not { } notations)
        {
            notations = new XElement("notations");
            if (note.Elements().FirstOrDefault(e => e.Name.LocalName is "lyric" or "play" or "listen") is { } after)
            {
                after.AddBeforeSelf(notations);
            }
            else
            {
                note.Add(notations);
            }
        }

        if (notations.Element("technical") is not { } technical)
        {
            notations.Add(technical = new XElement("technical"));
        }

        technical.Add(fingering);
    }

    // The ids QuickFixEditor gives notes without one (pcn1, pcn2, …, skipping ids in use), so both name notes alike.
    private static void EnsureIds(XDocument doc)
    {
        var used = new HashSet<string>(doc.Descendants().Select(e => (string?)e.Attribute("id")).OfType<string>(), StringComparer.Ordinal);
        var next = 0;
        foreach (var note in doc.Root!.Descendants("note").Where(n => n.Attribute("id") is null))
        {
            string id;
            do
            {
                id = $"pcn{++next}";
            }
            while (!used.Add(id));
            note.SetAttributeValue("id", id);
        }
    }

    internal static XDocument Parse(string xml)
    {
        using var reader = XmlReader.Create(new StringReader(xml), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
        return XDocument.Load(reader);
    }
}
