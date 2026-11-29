using System.Globalization;
using System.Text.Json;
using System.Xml.Linq;

namespace PianoCoach.Score;

public enum Hands { Both, Right, Left }

/// <summary>An expected event (R1) plus the note ids that draw it.</summary>
public sealed record ExpectedEvent(double Quarter, int Measure, double Beat, IReadOnlyList<int> Pitches, IReadOnlyList<string> NoteIds);

/// <summary>One sounding note for demo playback (tied notes merged into one).</summary>
public sealed record PlaybackNote(double OnMs, double OffMs, int Pitch, int Staff, IReadOnlyList<string> NoteIds);

/// <summary>Verovio's view of a score: timemap + MEI + note pitches, from which R1 events are derived.</summary>
public sealed class ScoreTimeline
{
    private readonly List<TimemapEntry> _entries;
    private readonly Dictionary<string, int> _staffOf;
    private readonly Dictionary<string, int> _measureNumber;
    private readonly Dictionary<string, string> _tieStartToEnd;
    private readonly HashSet<string> _tieEnds;
    private readonly Func<string, int> _pitchOf;

    private ScoreTimeline(List<TimemapEntry> entries, XDocument mei, Func<string, int> pitchOf)
    {
        _entries = entries;
        // Resolved now, while the toolkit still holds this score: later loads replace the toolkit's document.
        var pitches = new Dictionary<string, int>();
        foreach (var id in entries.SelectMany(e => e.On ?? []))
        {
            if (!pitches.ContainsKey(id))
            {
                pitches[id] = pitchOf(id);
            }
        }

        _pitchOf = id => pitches[id];
        _staffOf = [];
        _measureNumber = [];
        _tieStartToEnd = [];
        _tieEnds = [];

        foreach (var measure in mei.Descendants(Mei + "measure"))
        {
            var id = XmlId(measure);
            if (id is not null && int.TryParse((string?)measure.Attribute("n"), NumberStyles.Integer, CultureInfo.InvariantCulture, out var n))
            {
                _measureNumber[id] = n;
            }
        }
        foreach (var note in mei.Descendants(Mei + "note"))
        {
            var id = XmlId(note);
            var staff = note.Ancestors(Mei + "staff").FirstOrDefault();
            if (id is not null && staff is not null && int.TryParse((string?)staff.Attribute("n"), out var s))
            {
                _staffOf[id] = s;
            }
        }
        foreach (var tie in mei.Descendants(Mei + "tie"))
        {
            var start = ((string?)tie.Attribute("startid"))?.TrimStart('#');
            var end = ((string?)tie.Attribute("endid"))?.TrimStart('#');
            if (end is null)
            {
                continue;
            }

            _tieEnds.Add(end);
            if (start is not null)
            {
                _tieStartToEnd[start] = end;
            }
        }
        Tempo = entries.Select(e => e.Tempo).FirstOrDefault(t => t is not null) ?? 120;
    }

    private static readonly XNamespace Mei = "http://www.music-encoding.org/ns/mei";
    private static readonly XNamespace Xml = XNamespace.Xml;
    private static string? XmlId(XElement e) => (string?)e.Attribute(Xml + "id");

    public double Tempo { get; }

    /// <param name="timemapJson">Verovio renderToTimemap with includeMeasures=true, includeRests=false.</param>
    /// <param name="meiXml">Verovio getMEI output.</param>
    /// <param name="pitchOf">Note id → MIDI pitch (Verovio getMIDIValuesForElement).</param>
    public static ScoreTimeline Parse(string timemapJson, string meiXml, Func<string, int> pitchOf)
    {
        using var doc = JsonDocument.Parse(timemapJson);
        var entries = doc.RootElement.EnumerateArray().Select(e => new TimemapEntry
        {
            Qstamp = e.TryGetProperty("qstamp", out var q) ? q.GetDouble() : 0,
            Tstamp = e.TryGetProperty("tstamp", out var t) ? t.GetDouble() : 0,
            Tempo = e.TryGetProperty("tempo", out var tempo) ? tempo.GetDouble() : null,
            MeasureOn = e.TryGetProperty("measureOn", out var m) ? m.GetString() : null,
            On = e.TryGetProperty("on", out var on) ? [.. on.EnumerateArray().Select(x => x.GetString()!)] : null,
            Off = e.TryGetProperty("off", out var off) ? [.. off.EnumerateArray().Select(x => x.GetString()!)] : null,
        }).ToList();
        return new ScoreTimeline(entries, XDocument.Parse(meiXml), pitchOf);
    }

    /// <summary>Rule R1.</summary>
    public IReadOnlyList<ExpectedEvent> ExpectedEvents(Hands hands)
    {
        var result = new List<ExpectedEvent>();
        string? measureId = null;
        double measureStart = 0;
        foreach (var entry in _entries.OrderBy(e => e.Qstamp))
        {
            if (entry.MeasureOn is not null)
            {
                measureId = entry.MeasureOn;
                measureStart = entry.Qstamp;
            }
            if (entry.On is not { Count: > 0 })
            {
                continue;
            }

            var ids = entry.On
                .Where(id => !_tieEnds.Contains(id) && InHands(id, hands))
                .ToList();
            if (ids.Count == 0)
            {
                continue;
            }

            var pitches = ids.Select(_pitchOf).Distinct().Order().ToList();
            var measure = measureId is not null && _measureNumber.TryGetValue(measureId, out var n) ? n : 0;
            result.Add(new ExpectedEvent(entry.Qstamp, measure, entry.Qstamp - measureStart + 1, pitches, ids));
        }
        return result;
    }

    /// <summary>Length of measure <paramref name="number"/> in quarter notes (0 if it is not in the score).</summary>
    public double MeasureQuarters(int number)
    {
        var starts = _entries.Where(e => e.MeasureOn is not null).OrderBy(e => e.Qstamp).ToList();
        var end = _entries.Count == 0 ? 0 : _entries.Max(e => e.Qstamp);
        for (var i = 0; i < starts.Count; i++)
        {
            if (_measureNumber.TryGetValue(starts[i].MeasureOn!, out var n) && n == number)
            {
                return (i + 1 < starts.Count ? starts[i + 1].Qstamp : end) - starts[i].Qstamp;
            }
        }
        return 0;
    }

    private bool InHands(string id, Hands hands)
    {
        var staff = _staffOf.GetValueOrDefault(id);
        return hands switch
        {
            Hands.Right => staff == 1,
            Hands.Left => staff == 2,
            _ => staff is 1 or 2,
        };
    }

    /// <summary>All notes of both staves for demo playback; a tie chain sounds once until its last note ends.</summary>
    public IReadOnlyList<PlaybackNote> PlaybackNotes()
    {
        var onAt = new Dictionary<string, double>();
        var offAt = new Dictionary<string, double>();
        foreach (var e in _entries)
        {
            foreach (var id in e.On ?? [])
            {
                onAt[id] = e.Tstamp;
            }

            foreach (var id in e.Off ?? [])
            {
                offAt[id] = e.Tstamp;
            }
        }
        var lastTime = _entries.Count == 0 ? 0 : _entries.Max(e => e.Tstamp);
        var notes = new List<PlaybackNote>();
        foreach (var (id, on) in onAt)
        {
            if (_tieEnds.Contains(id))
            {
                continue;
            }

            var chain = new List<string> { id };
            var last = id;
            while (_tieStartToEnd.TryGetValue(last, out var next) && chain.Count < 64)
            {
                chain.Add(next);
                last = next;
            }
            var off = offAt.TryGetValue(last, out var o) ? o : lastTime;
            notes.Add(new PlaybackNote(on, off, _pitchOf(id), _staffOf.GetValueOrDefault(id), chain));
        }
        return [.. notes.OrderBy(n => n.OnMs).ThenBy(n => n.Pitch)];
    }

    private sealed class TimemapEntry
    {
        public double Qstamp { get; set; }
        public double Tstamp { get; set; }
        public double? Tempo { get; set; }
        public string? MeasureOn { get; set; }
        public List<string>? On { get; set; }
        public List<string>? Off { get; set; }
    }
}
