package pianocoach.score

import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import java.util.zip.ZipException
import java.util.zip.ZipInputStream

class ScoreImportException(
    val reason: Reason,
) : Exception(reason.message) {
    enum class Reason(
        val message: String,
    ) {
        EMPTY("The file is empty"),
        TOO_LARGE("The file is larger than 20 MB"),
        NOT_MUSICXML("The file is not MusicXML (.musicxml, .xml or .mxl)"),
    }
}

/**
 * Rules for scores the user imports (AN9), free of Android so they are unit tested; the app only
 * does the file access. Content decides, not the file name. A compressed `.mxl` is unpacked here,
 * so every stored score is one UTF-8 MusicXML file.
 */
object ScoreImport {
    const val MAX_BYTES = 20 * 1024 * 1024
    private val ZIP_MAGIC = byteArrayOf(0x50, 0x4B, 0x03, 0x04)

    /** Reads at most [limit] bytes, failing as soon as more are available, so a huge file never fills memory. */
    fun readBounded(
        input: InputStream,
        limit: Int = MAX_BYTES,
    ): ByteArray {
        val out = ByteArrayOutputStream()
        val buf = ByteArray(64 * 1024)
        while (true) {
            val n = input.read(buf)
            if (n < 0) break
            out.write(buf, 0, n)
            if (out.size() > limit) throw ScoreImportException(ScoreImportException.Reason.TOO_LARGE)
        }
        return out.toByteArray()
    }

    /** The MusicXML text of [data], plain or compressed; throws [ScoreImportException] otherwise. */
    fun musicXml(data: ByteArray): String {
        if (data.isEmpty()) throw ScoreImportException(ScoreImportException.Reason.EMPTY)
        if (data.size > MAX_BYTES) throw ScoreImportException(ScoreImportException.Reason.TOO_LARGE)
        val text = if (data.startsWith(ZIP_MAGIC)) decode(unpackMxl(data)) else decode(data)
        if (rootElement(text) !in SCORE_ROOTS) notMusicXml()
        return text
    }

    /**
     * The name of the document element: skips the XML declaration, comments, processing
     * instructions and the DOCTYPE (without reading any entity or external resource), then reads
     * the first start tag. Null if the prolog is malformed or anything else comes first.
     */
    fun rootElement(text: String): String? {
        var i = 0
        while (true) {
            while (i < text.length && text[i].isWhitespace()) i++
            if (i >= text.length || text[i] != '<') return null
            i =
                when {
                    text.startsWith("<?", i) -> text.indexOf("?>", i + 2).takeIf { it >= 0 }?.plus(2)
                    text.startsWith("<!--", i) -> text.indexOf("-->", i + 4).takeIf { it >= 0 }?.plus(3)
                    text.startsWith("<!DOCTYPE", i) -> doctypeEnd(text, i + 9)
                    text.startsWith("<!", i) -> null
                    else -> {
                        val start = i + 1
                        var end = start
                        while (end < text.length && (text[end].isLetterOrDigit() || text[end] in "-_.:")) end++
                        val delimiter = text.getOrNull(end)
                        return if (end > start && (delimiter == '>' || delimiter == '/' || delimiter?.isWhitespace() == true)) {
                            text.substring(start, end)
                        } else {
                            null
                        }
                    }
                } ?: return null
        }
    }

    private fun doctypeEnd(
        text: String,
        from: Int,
    ): Int? {
        var i = from
        var quote: Char? = null
        var subset = false
        while (i < text.length) {
            val c = text[i]
            when {
                quote != null -> if (c == quote) quote = null
                c == '"' || c == '\'' -> quote = c
                c == '[' -> subset = true
                c == ']' -> subset = false
                c == '>' && !subset -> return i + 1
            }
            i++
        }
        return null
    }

    /**
     * Uncompressed MusicXML: UTF-8 (with or without BOM) or UTF-16 with a BOM, strictly. The XML
     * declaration is rewritten to UTF-8 because Verovio gets the text as UTF-8.
     */
    fun decode(data: ByteArray): String {
        val (charset, skip) =
            when {
                data.startsWith(byteArrayOf(0xFF.toByte(), 0xFE.toByte())) -> Charsets.UTF_16LE to 2
                data.startsWith(byteArrayOf(0xFE.toByte(), 0xFF.toByte())) -> Charsets.UTF_16BE to 2
                data.startsWith(byteArrayOf(0xEF.toByte(), 0xBB.toByte(), 0xBF.toByte())) -> Charsets.UTF_8 to 3
                else -> Charsets.UTF_8 to 0
            }
        val text =
            try {
                strict(charset).decode(ByteBuffer.wrap(data, skip, data.size - skip)).toString()
            } catch (e: CharacterCodingException) {
                notMusicXml()
            }
        if (text.contains('\u0000')) notMusicXml()
        return utf8Declaration(text)
    }

    /**
     * The root score of a compressed MusicXML archive: the `rootfile` named in
     * `META-INF/container.xml`, else the first `.musicxml`/`.xml` entry outside `META-INF/`.
     * Every entry counts, kept or not: at most [MAX_ENTRIES] entries (directories included) and
     * [MAX_BYTES] unpacked in total, so a zip bomb is refused. Skipped entries are still read
     * (and discarded) within that total. A repeated entry name makes the archive ambiguous and
     * is refused as not MusicXML.
     */
    fun unpackMxl(data: ByteArray): ByteArray {
        val entries = mutableMapOf<String, ByteArray>()
        val names = mutableSetOf<String>()
        var count = 0
        var total = 0L
        val sink = ByteArray(64 * 1024)
        try {
            ZipInputStream(ByteArrayInputStream(data)).use { zip ->
                while (true) {
                    val entry = zip.nextEntry ?: break
                    if (++count > MAX_ENTRIES) throw ScoreImportException(ScoreImportException.Reason.TOO_LARGE)
                    val name = entry.name
                    if (!names.add(name)) notMusicXml()
                    val wanted =
                        !entry.isDirectory &&
                            (name == CONTAINER || (!name.startsWith("META-INF/") && (name.endsWith(".musicxml") || name.endsWith(".xml"))))
                    val remaining = MAX_BYTES - total
                    if (wanted) {
                        val bytes = readBounded(zip, remaining.toInt())
                        total += bytes.size
                        entries[name] = bytes
                    } else {
                        while (true) {
                            val n = zip.read(sink)
                            if (n < 0) break
                            total += n
                            if (total > MAX_BYTES) throw ScoreImportException(ScoreImportException.Reason.TOO_LARGE)
                        }
                    }
                }
            }
        } catch (e: ZipException) {
            notMusicXml()
        }
        val root =
            entries[CONTAINER]
                ?.let { runCatching { decode(it) }.getOrNull() }
                ?.let { Regex("""<rootfile[^>]*full-path\s*=\s*["']([^"']+)["']""").find(it)?.groupValues?.get(1) }
        return root?.let { entries[it] }
            ?: entries.entries.firstOrNull { it.key != CONTAINER }?.value
            ?: notMusicXml()
    }

    /**
     * A safe file name for the stored copy: the original base name without path or control
     * characters, `.musicxml`, and " 2", " 3"… if the name is taken (case-insensitive).
     */
    fun storedName(
        original: String,
        existing: Set<String>,
    ): String {
        var base = original.split('/', '\\').last()
        val dot = base.lastIndexOf('.')
        if (dot > 0) base = base.substring(0, dot)
        base = base.filter { !it.isISOControl() && it != ':' }.trim { it.isWhitespace() || it == '.' }
        if (base.isEmpty()) base = "Score"
        base = base.take(100)
        val taken = existing.map { it.lowercase() }.toSet()
        var name = "$base.$EXTENSION"
        var copy = 2
        while (name.lowercase() in taken) name = "$base ${copy++}.$EXTENSION"
        return name
    }

    /** The title written in a MusicXML text, if any. */
    fun title(musicXml: String): String? =
        listOf("work-title", "movement-title").firstNotNullOfOrNull { tag ->
            Regex("<$tag>([^<]*)</$tag>")
                .find(musicXml)
                ?.groupValues
                ?.get(1)
                ?.trim()
                ?.takeIf { it.isNotEmpty() }
        }

    /** The composer a MusicXML text names (`<creator type="composer">`), if any. */
    fun composer(musicXml: String): String? =
        Regex("""<creator\b[^>]*\btype\s*=\s*["']composer["'][^>]*>([^<]*)</creator>""")
            .find(musicXml)
            ?.groupValues
            ?.get(1)
            ?.trim()
            ?.takeIf { it.isNotEmpty() }

    const val EXTENSION = "musicxml"
    private const val CONTAINER = "META-INF/container.xml"
    const val MAX_ENTRIES = 1000
    private val SCORE_ROOTS = setOf("score-partwise", "score-timewise")

    private fun notMusicXml(): Nothing = throw ScoreImportException(ScoreImportException.Reason.NOT_MUSICXML)

    private fun strict(charset: Charset) =
        charset
            .newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)

    private fun utf8Declaration(text: String): String {
        if (!text.startsWith("<?xml")) return text
        val end = text.indexOf("?>").takeIf { it >= 0 } ?: return text
        val declaration = text.substring(0, end + 2).replace(Regex("""encoding\s*=\s*["'][^"']*["']"""), "encoding=\"UTF-8\"")
        return declaration + text.substring(end + 2)
    }

    private fun ByteArray.startsWith(prefix: ByteArray) = size >= prefix.size && prefix.indices.all { this[it] == prefix[it] }
}
