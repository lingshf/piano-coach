using System.Xml;
using System.Xml.Linq;

namespace PianoCoach.Score;

/// <summary>
/// Repairs of recognised (OMR) MusicXML that R8.3 would otherwise reject. Only for Audiveris output, which the player
/// proof-reads against the original; imported MusicXML is never changed.
/// </summary>
public static class OmrRepair
{
    /// <summary>Most repairs made to one score before it is given up.</summary>
    public const int MaxRepairs = 8;

    /// <summary>
    /// <paramref name="musicXml"/> without the ending (volta) marks of the measures at 0-based positions
    /// <paramref name="first"/>..<paramref name="last"/> of every part: a volta bracket Audiveris saw where the score has
    /// no repeat sign is a misreading, and without it the measures are simply played once.
    /// </summary>
    public static string WithoutEndings(string musicXml, int first, int last)
    {
        using var reader = XmlReader.Create(new StringReader(musicXml), new XmlReaderSettings { DtdProcessing = DtdProcessing.Ignore, XmlResolver = null });
        var doc = XDocument.Load(reader, LoadOptions.PreserveWhitespace);
        foreach (var part in doc.Root!.Elements().Where(e => e.Name.LocalName == "part"))
        {
            var measures = part.Elements().Where(e => e.Name.LocalName == "measure").ToList();
            for (var i = Math.Max(0, first); i <= last && i < measures.Count; i++)
            {
                measures[i].Elements()
                    .Where(e => e.Name.LocalName == "barline")
                    .SelectMany(b => b.Elements().Where(e => e.Name.LocalName == "ending"))
                    .ToList()
                    .ForEach(e => e.Remove());
            }
        }

        // Verovio recognises MusicXML by its XML declaration, which XDocument.ToString leaves out.
        return (doc.Declaration ?? new XDeclaration("1.0", "UTF-8", null)) + "\n" + doc.ToString(SaveOptions.DisableFormatting);
    }
}
