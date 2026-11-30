package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import java.text.Normalizer

/** A text in both languages; [pinyin] (toneless, syllables split by spaces) is for search only. */
data class Bilingual(val zh: String, val en: String, val pinyin: String? = null) {
    fun inLanguage(chinese: Boolean) = if (chinese) zh else en

    fun other(chinese: Boolean) = if (chinese) en else zh

    /** [inLanguage], or the other language when that one is empty (an imported piece may have only one). */
    fun shown(chinese: Boolean) = inLanguage(chinese).ifBlank { other(chinese) }

    /** The other language for a second line, or null when there is none to add. */
    fun second(chinese: Boolean) = other(chinese).takeIf { it.isNotBlank() && inLanguage(chinese).isNotBlank() }
}

data class LibraryLevel(val level: Int, val name: Bilingual, val description: Bilingual)

data class TagFacet(val id: String, val label: Bilingual, val values: Map<String, Bilingual>)

/** One catalog piece (D12). [file] is relative to `fixtures/`. */
data class LibraryPiece(
    val id: String,
    val title: Bilingual,
    val composer: Bilingual,
    val level: Int?,
    val tags: Set<String>,
    val key: String?,
    val metre: String?,
    val durationSeconds: Int?,
    val source: String,
    val file: String?,
    val licence: String?,
    val attribution: String?,
) {
    val length: PieceLength? get() = durationSeconds?.let(PieceLength::of)
}

/** Derived from the duration, never stored (D12): short < 1 min, medium 1–3 min, long > 3 min. */
enum class PieceLength(val label: Bilingual) {
    SHORT(Bilingual("短", "Short")),
    MEDIUM(Bilingual("中", "Medium")),
    LONG(Bilingual("长", "Long")),
    ;

    companion object {
        fun of(seconds: Int) =
            when {
                seconds < 60 -> SHORT
                seconds <= 180 -> MEDIUM
                else -> LONG
            }
    }
}

enum class LibrarySort { LEVEL, TITLE, RECENT }

/**
 * What the library shows (docs/ux.md "Library"): one level or all ([level] null; [unrated] for the
 * "未分级 Unrated" shelf), tags OR within a facet and AND across facets, lengths OR, and a search.
 */
data class LibraryFilter(
    val level: Int? = null,
    val unrated: Boolean = false,
    val tags: Set<String> = emptySet(),
    val lengths: Set<PieceLength> = emptySet(),
    val query: String = "",
    val sort: LibrarySort = LibrarySort.LEVEL,
) {
    val active get() = level != null || unrated || tags.isNotEmpty() || lengths.isNotEmpty() || query.isNotBlank()
}

class LibraryCatalog(
    val levels: List<LibraryLevel>,
    val facets: List<TagFacet>,
    val pieces: List<LibraryPiece>,
) {
    fun level(n: Int?) = levels.firstOrNull { it.level == n }

    /** The facet a tag belongs to, or null for a tag outside the vocabulary. */
    fun facetOf(tag: String) = facets.firstOrNull { tag in it.values }

    /**
     * The [items] that pass [filter], sorted. [pieceOf] gives an item's catalog record (null for an
     * imported score with none: it has no level, tags or length); [titleOf] its title for sorting
     * and [lastPractisedMs] when it was last practised, for [LibrarySort.RECENT].
     */
    fun <T> select(
        items: List<T>,
        filter: LibraryFilter,
        pieceOf: (T) -> LibraryPiece?,
        titleOf: (T) -> String,
        lastPractisedMs: (T) -> Long? = { null },
    ): List<T> {
        val byFacet = filter.tags.groupBy { facetOf(it)?.id }
        val kept =
            items.filter { item ->
                val p = pieceOf(item)
                (filter.level == null || p?.level == filter.level) &&
                    (!filter.unrated || p?.level == null) &&
                    byFacet.values.all { tags -> p != null && tags.any { it in p.tags } } &&
                    (filter.lengths.isEmpty() || p?.length in filter.lengths) &&
                    (
                        filter.query.isBlank() ||
                            p == null &&
                            LibrarySearch.matchesText(filter.query, titleOf(item)) ||
                            p != null &&
                            LibrarySearch.matches(filter.query, p)
                    )
            }
        val byTitle = compareBy<T> { Normalizer.normalize(titleOf(it), Normalizer.Form.NFD).lowercase() }
        return when (filter.sort) {
            LibrarySort.LEVEL -> kept.sortedWith(compareBy<T> { pieceOf(it)?.level ?: Int.MAX_VALUE })
            LibrarySort.TITLE -> kept.sortedWith(byTitle)
            LibrarySort.RECENT -> kept.sortedWith(compareByDescending<T> { lastPractisedMs(it) ?: Long.MIN_VALUE })
        }
    }

    companion object {
        const val UNRATED_ZH = "未分级"
        const val UNRATED_EN = "Unrated"

        /** Reads `catalog.json`; throws [IllegalArgumentException] if it is not a library catalog. */
        fun parse(text: String): LibraryCatalog =
            try {
                val root = Json.parseToJsonElement(text).jsonObject
                LibraryCatalog(
                    levels =
                        root.getValue("levels").jsonArray.map { it.jsonObject }.map {
                            LibraryLevel(it.getValue("level").jsonPrimitive.int, it.bilingual("name"), it.bilingual("description"))
                        },
                    facets =
                        root.getValue("tags").jsonObject.map { (id, f) ->
                            val o = f.jsonObject
                            TagFacet(id, o.bilingual("label"), o.getValue("values").jsonObject.mapValues { (_, v) -> v.jsonObject.toBilingual() })
                        },
                    pieces = root.getValue("pieces").jsonArray.map { piece(it.jsonObject) },
                )
            } catch (e: IllegalArgumentException) {
                throw e
            } catch (e: Exception) {
                throw IllegalArgumentException("Not a library catalog", e)
            }

        private fun JsonObject.str(key: String): String? = get(key)?.takeIf { it !is kotlinx.serialization.json.JsonNull }?.jsonPrimitive?.content

        private fun JsonElement.toBilingual(): Bilingual {
            val o = jsonObject
            return Bilingual(o.str("zh").orEmpty(), o.str("en").orEmpty(), o.str("pinyin"))
        }

        private fun JsonObject.bilingual(key: String) = getValue(key).toBilingual()

        private fun piece(o: JsonObject) =
            LibraryPiece(
                id = o.str("id") ?: throw IllegalArgumentException("A piece has no id"),
                title = o.bilingual("title"),
                composer = o.bilingual("composer"),
                level = o.str("level")?.toInt(),
                tags =
                    o["tags"]
                        ?.jsonArray
                        ?.map { it.jsonPrimitive.content }
                        ?.toSet()
                        .orEmpty(),
                key = o.str("key"),
                metre = o.str("metre"),
                durationSeconds = o.str("durationSeconds")?.toDouble()?.toInt(),
                source = o.str("source") ?: "bundled",
                file = o.str("file"),
                licence = (o["licence"] as? JsonObject)?.str("name"),
                attribution = o.str("attribution"),
            )
    }
}

/**
 * Library search (docs/ux.md): one box matches the Chinese and English titles, the composer and the
 * pinyin, either as whole syllables or as their initials ("mlh" finds 茉莉花), ignoring case, spaces
 * and accents.
 */
object LibrarySearch {
    fun matches(
        query: String,
        piece: LibraryPiece,
    ): Boolean {
        val q = fold(query)
        if (q.isEmpty()) return true
        val texts = listOf(piece.title, piece.composer).flatMap { listOfNotNull(it.zh, it.en, it.pinyin) }
        if (texts.any { q in fold(it) }) return true
        return listOfNotNull(piece.title.pinyin, piece.composer.pinyin).any { initials(it).contains(q) }
    }

    /** For a score with no catalog record: its title only. */
    fun matchesText(
        query: String,
        text: String,
    ): Boolean = fold(query).let { it.isEmpty() || it in fold(text) }

    /** Lower case, without accents, spaces or punctuation. */
    fun fold(s: String): String =
        Normalizer
            .normalize(s, Normalizer.Form.NFD)
            .replace(Regex("\\p{Mn}+"), "")
            .lowercase()
            .filter { it.isLetterOrDigit() }

    private fun initials(pinyin: String) =
        pinyin
            .split(' ', '-', '\'')
            .filter { it.isNotBlank() }
            .joinToString("") { fold(it).take(1) }
}
