using System.IO.Compression;
using System.Text;
using System.Text.RegularExpressions;

namespace PianoCoach.Score;

public enum ImportFailure { Empty, TooLarge, NotMusicXml }

public sealed class ScoreImportException : Exception
{
    public ScoreImportException(ImportFailure reason)
        : base(reason switch
        {
            ImportFailure.Empty => "The file is empty.",
            ImportFailure.TooLarge => "The file is larger than 20 MB.",
            _ => "The file is not MusicXML (.musicxml, .xml or .mxl).",
        })
    {
        Reason = reason;
    }

    public ScoreImportException()
        : this(ImportFailure.NotMusicXml)
    {
    }

    public ScoreImportException(string message)
        : base(message)
    {
    }

    public ScoreImportException(string message, Exception innerException)
        : base(message, innerException)
    {
    }

    public ImportFailure Reason { get; } = ImportFailure.NotMusicXml;
}

/// <summary>
/// Rules for scores the user imports (W8), free of WinUI so they are unit tested; the app only does the file access.
/// Content decides, not the file name. A compressed .mxl is unpacked here, so every stored score is one UTF-8 MusicXML file.
/// </summary>
public static partial class ScoreImport
{
    public const int MaxBytes = 20 * 1024 * 1024;
    public const int MaxEntries = 1000;
    public const string Extension = "musicxml";
    private const string Container = "META-INF/container.xml";

    /// <summary>Reads at most <paramref name="limit"/> bytes, failing as soon as more are available, so a huge file never fills memory.</summary>
    public static byte[] ReadBounded(Stream input, int limit = MaxBytes)
    {
        ArgumentNullException.ThrowIfNull(input);
        using var output = new MemoryStream();
        var buffer = new byte[64 * 1024];
        int n;
        while ((n = input.Read(buffer, 0, buffer.Length)) > 0)
        {
            output.Write(buffer, 0, n);
            if (output.Length > limit)
            {
                throw new ScoreImportException(ImportFailure.TooLarge);
            }
        }

        return output.ToArray();
    }

    /// <summary>The MusicXML text of <paramref name="data"/>, plain or compressed; throws <see cref="ScoreImportException"/> otherwise.</summary>
    public static string MusicXml(byte[] data)
    {
        ArgumentNullException.ThrowIfNull(data);
        if (data.Length == 0)
        {
            throw new ScoreImportException(ImportFailure.Empty);
        }

        if (data.Length > MaxBytes)
        {
            throw new ScoreImportException(ImportFailure.TooLarge);
        }

        var isZip = data.AsSpan().StartsWith((byte[])[0x50, 0x4B, 0x03, 0x04]);
        var text = Decode(isZip ? UnpackMxl(data) : data);
        if (RootElement(text) is not ("score-partwise" or "score-timewise"))
        {
            throw new ScoreImportException(ImportFailure.NotMusicXml);
        }

        return text;
    }

    /// <summary>
    /// The name of the document element: skips the XML declaration, comments, processing instructions and the DOCTYPE
    /// (without reading any entity or external resource), then reads the first start tag. Null if anything else comes first.
    /// </summary>
    public static string? RootElement(string text)
    {
        ArgumentNullException.ThrowIfNull(text);
        var i = 0;
        while (true)
        {
            while (i < text.Length && char.IsWhiteSpace(text[i]))
            {
                i++;
            }

            if (i >= text.Length || text[i] != '<')
            {
                return null;
            }

            int? next;
            if (Starts(text, i, "<?"))
            {
                next = End(text.IndexOf("?>", i + 2, StringComparison.Ordinal), 2);
            }
            else if (Starts(text, i, "<!--"))
            {
                next = End(text.IndexOf("-->", i + 4, StringComparison.Ordinal), 3);
            }
            else if (Starts(text, i, "<!DOCTYPE"))
            {
                next = DoctypeEnd(text, i + 9);
            }
            else if (Starts(text, i, "<!"))
            {
                next = null;
            }
            else
            {
                var start = i + 1;
                var end = start;
                while (end < text.Length && (char.IsLetterOrDigit(text[end]) || "-_.:".Contains(text[end], StringComparison.Ordinal)))
                {
                    end++;
                }

                var ok = end > start && end < text.Length && (text[end] is '>' or '/' || char.IsWhiteSpace(text[end]));
                return ok ? text[start..end] : null;
            }

            if (next is not int n)
            {
                return null;
            }

            i = n;
        }
    }

    /// <summary>Uncompressed MusicXML: UTF-8 (with or without BOM) or UTF-16 with a BOM, strictly. The declaration is rewritten to UTF-8 because Verovio reads UTF-8.</summary>
    public static string Decode(byte[] data)
    {
        ArgumentNullException.ThrowIfNull(data);
        var span = data.AsSpan();
        (Encoding encoding, int skip) = span switch
        {
            [0xFF, 0xFE, ..] => ((Encoding)new UnicodeEncoding(false, false, true), 2),
            [0xFE, 0xFF, ..] => (new UnicodeEncoding(true, false, true), 2),
            [0xEF, 0xBB, 0xBF, ..] => (new UTF8Encoding(false, true), 3),
            _ => (new UTF8Encoding(false, true), 0),
        };
        string text;
        try
        {
            text = encoding.GetString(data, skip, data.Length - skip);
        }
        catch (DecoderFallbackException)
        {
            throw new ScoreImportException(ImportFailure.NotMusicXml);
        }

        if (text.Contains('\0', StringComparison.Ordinal))
        {
            throw new ScoreImportException(ImportFailure.NotMusicXml);
        }

        return Utf8Declaration(text);
    }

    /// <summary>
    /// The root score of a compressed MusicXML archive: the rootfile named in META-INF/container.xml, else the first
    /// .musicxml/.xml entry outside META-INF/. Every entry counts, kept or not: at most <see cref="MaxEntries"/> entries
    /// (directories included) and <see cref="MaxBytes"/> unpacked in total, measured by reading, not by the declared sizes.
    /// A repeated entry name makes the archive ambiguous and is refused.
    /// </summary>
    public static byte[] UnpackMxl(byte[] data)
    {
        ArgumentNullException.ThrowIfNull(data);
        var kept = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        var order = new List<string>();
        var names = new HashSet<string>(StringComparer.Ordinal);
        long total = 0;
        try
        {
            using var zip = new ZipArchive(new MemoryStream(data, false), ZipArchiveMode.Read);
            if (zip.Entries.Count > MaxEntries)
            {
                throw new ScoreImportException(ImportFailure.TooLarge);
            }

            foreach (var entry in zip.Entries)
            {
                var name = entry.FullName;
                if (!names.Add(name))
                {
                    throw new ScoreImportException(ImportFailure.NotMusicXml);
                }

                var isDirectory = name.EndsWith('/');
                var wanted = !isDirectory && (name == Container || (!name.StartsWith("META-INF/", StringComparison.Ordinal)
                    && (name.EndsWith(".musicxml", StringComparison.Ordinal) || name.EndsWith(".xml", StringComparison.Ordinal))));
                using var stream = entry.Open();
                var bytes = ReadBounded(stream, (int)(MaxBytes - total));
                total += bytes.Length;
                if (wanted)
                {
                    kept[name] = bytes;
                    order.Add(name);
                }
            }
        }
        catch (Exception e) when (e is InvalidDataException or NotSupportedException or IOException)
        {
            throw new ScoreImportException(ImportFailure.NotMusicXml);
        }

        string? root = null;
        if (kept.TryGetValue(Container, out var container))
        {
            try
            {
                var match = RootfilePattern().Match(Decode(container));
                root = match.Success ? match.Groups[1].Value : null;
            }
            catch (ScoreImportException)
            {
                root = null;
            }
        }

        if (root is not null && kept.TryGetValue(root, out var rootBytes))
        {
            return rootBytes;
        }

        var first = order.FirstOrDefault(n => n != Container);
        return first is null ? throw new ScoreImportException(ImportFailure.NotMusicXml) : kept[first];
    }

    /// <summary>A safe file name for the stored copy: the original base name without path or control characters, .musicxml, and " 2", " 3"… if taken (case-insensitive).</summary>
    public static string StoredName(string original, IEnumerable<string> existing)
    {
        ArgumentNullException.ThrowIfNull(original);
        var baseName = original.Split('/', '\\')[^1];
        var dot = baseName.LastIndexOf('.');
        if (dot > 0)
        {
            baseName = baseName[..dot];
        }

        var invalid = Path.GetInvalidFileNameChars();
        baseName = new string([.. baseName.Where(c => !char.IsControl(c) && c != ':' && !invalid.Contains(c))]).Trim().Trim('.').Trim();
        if (baseName.Length == 0)
        {
            baseName = "Score";
        }

        if (baseName.Length > 100)
        {
            baseName = baseName[..100];
        }

        var taken = new HashSet<string>(existing, StringComparer.OrdinalIgnoreCase);
        var name = $"{baseName}.{Extension}";
        for (var copy = 2; taken.Contains(name); copy++)
        {
            name = $"{baseName} {copy}.{Extension}";
        }

        return name;
    }

    private static bool Starts(string text, int at, string prefix) => string.CompareOrdinal(text, at, prefix, 0, prefix.Length) == 0;

    private static int? End(int index, int length) => index < 0 ? null : index + length;

    private static int? DoctypeEnd(string text, int from)
    {
        char? quote = null;
        var subset = false;
        for (var i = from; i < text.Length; i++)
        {
            var c = text[i];
            if (quote is not null)
            {
                if (c == quote)
                {
                    quote = null;
                }
            }
            else if (c is '"' or '\'')
            {
                quote = c;
            }
            else if (c == '[')
            {
                subset = true;
            }
            else if (c == ']')
            {
                subset = false;
            }
            else if (c == '>' && !subset)
            {
                return i + 1;
            }
        }

        return null;
    }

    private static string Utf8Declaration(string text)
    {
        if (!text.StartsWith("<?xml", StringComparison.Ordinal))
        {
            return text;
        }

        var end = text.IndexOf("?>", StringComparison.Ordinal);
        if (end < 0)
        {
            return text;
        }

        var declaration = EncodingPattern().Replace(text[..(end + 2)], "encoding=\"UTF-8\"");
        return declaration + text[(end + 2)..];
    }

    [GeneratedRegex("""<rootfile[^>]*full-path\s*=\s*["']([^"']+)["']""")]
    private static partial Regex RootfilePattern();

    [GeneratedRegex("""encoding\s*=\s*["'][^"']*["']""")]
    private static partial Regex EncodingPattern();
}
