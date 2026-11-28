using System.Text.Json.Nodes;

namespace PianoCoach.Score;

/// <summary>A loaded score: its R1 timeline, its drawn pages, and the link from a note id to its page.</summary>
public sealed class ScoreDocument
{
    private readonly Dictionary<string, int> _pageOfNote;

    private ScoreDocument(ScoreTimeline timeline, IReadOnlyList<SvgForDirect2D.Page> pages, Dictionary<string, int> pageOfNote)
    {
        Timeline = timeline;
        Pages = pages;
        _pageOfNote = pageOfNote;
    }

    public ScoreTimeline Timeline { get; }

    /// <summary>Pages normalized for Direct2D, in order.</summary>
    public IReadOnlyList<SvgForDirect2D.Page> Pages { get; }

    /// <summary>0-based page that draws <paramref name="noteId"/>, or -1.</summary>
    public int PageOf(string noteId) => _pageOfNote.GetValueOrDefault(noteId, -1);

    /// <param name="pageWidth">Verovio page width in its units (default page is 2100).</param>
    public static ScoreDocument Load(VerovioToolkit toolkit, string musicXml, int pageWidth = 2100, int scale = 40)
    {
        toolkit.SetOptions(new JsonObject
        {
            ["xmlIdSeed"] = 1,
            ["pageWidth"] = pageWidth,
            ["scale"] = scale,
            ["adjustPageHeight"] = true,
            ["minLastJustification"] = 0,
            ["footer"] = "none",
            ["header"] = "none",
        });
        var timeline = toolkit.LoadTimeline(musicXml);
        var pages = Enumerable.Range(1, toolkit.PageCount)
            .Select(p => SvgForDirect2D.Normalize(toolkit.RenderToSvg(p)))
            .ToList();
        var map = new Dictionary<string, int>();
        foreach (var id in timeline.PlaybackNotes().SelectMany(n => n.NoteIds).Distinct())
        {
            map[id] = toolkit.GetPageWithElement(id) - 1;
        }

        return new ScoreDocument(timeline, pages, map);
    }
}
