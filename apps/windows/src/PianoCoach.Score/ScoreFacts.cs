using System.Globalization;
using System.Xml;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// The library details of a MusicXML score, worked out the way fixtures/tools/validate_library.py checks the catalog:
/// the opening tempo, the measures and the seconds in performance order under the tempo map, the first key and time
/// signature, and the title and composer the file names (to prefill an import).
/// </summary>
public sealed record ScoreFacts(string Title, string Composer, string Key, string Metre, double Tempo, int Measures, int DurationSeconds)
{
    private static readonly string[] MajorKeys = ["Cb", "Gb", "Db", "Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#"];
    private static readonly string[] MinorKeys = ["Ab", "Eb", "Bb", "F", "C", "G", "D", "A", "E", "B", "F#", "C#", "G#", "D#", "A#"];

    public static ScoreFacts None { get; } = new("", "", "", "", 0, 0, 0);

    /// <summary>The facts of <paramref name="musicXml"/>; <see cref="None"/> for what is not a readable score-partwise.</summary>
    public static ScoreFacts Read(string musicXml)
    {
        XElement root;
        try
        {
            using var reader = XmlReader.Create(new StringReader(musicXml), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
            root = XDocument.Load(reader).Root!;
        }
        catch (XmlException)
        {
            return None;
        }

        string Text(XElement? e) => e?.Value.Trim() ?? "";
        XElement? First(XElement parent, string name) => parent.Descendants().FirstOrDefault(e => e.Name.LocalName == name);
        XElement? Child(XElement? parent, string name) => parent?.Elements().FirstOrDefault(e => e.Name.LocalName == name);

        var title = Text(Child(Child(root, "work"), "work-title"));
        if (title.Length == 0)
        {
            title = Text(Child(root, "movement-title"));
        }

        var composer = Text(Child(root, "identification")?.Elements()
            .FirstOrDefault(e => e.Name.LocalName == "creator" && (string?)e.Attribute("type") == "composer"));

        var key = "";
        if (First(root, "key") is { } k && int.TryParse(Text(Child(k, "fifths")), NumberStyles.Integer, CultureInfo.InvariantCulture, out var fifths) && fifths is >= -7 and <= 7)
        {
            key = Text(Child(k, "mode")) == "minor" ? $"{MinorKeys[fifths + 7]} minor" : $"{MajorKeys[fifths + 7]} major";
        }

        var metre = First(root, "time") is { } t && Text(Child(t, "beats")) is { Length: > 0 } beats && Text(Child(t, "beat-type")) is { Length: > 0 } type
            ? $"{beats}/{type}"
            : "4/4";

        PerformanceScore? score;
        try
        {
            score = PerformanceScore.TryParse(musicXml);
        }
        catch (UnsupportedScoreException)
        {
            score = null;
        }

        if (score is null || score.Measures.Count == 0)
        {
            return new(title, composer, key, metre, 0, 0, 0);
        }

        var last = score.Measures[^1];
        var seconds = (int)Math.Round(ScoreTimeline.QuarterToMs(score.TempoMap, last.Quarter + last.Length) / 1000, MidpointRounding.AwayFromZero);
        return new(title, composer, key, metre, score.Tempo, score.Measures.Count, seconds);
    }
}
