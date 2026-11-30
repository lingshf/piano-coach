package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/**
 * The library details of an imported piece (docs/ux.md "Imported and private pieces"): both titles,
 * composer, level and tags, prefilled from the file. With them it shows in the library like a
 * built-in piece; [level] null is "未分级 Unrated".
 */
data class ImportDetails(
    val title: Bilingual,
    val composer: Bilingual = Bilingual("", ""),
    val level: Int? = null,
    val tags: Set<String> = emptySet(),
) {
    /** The title to show in [chinese] or, if that one is empty, the other language. */
    fun shownTitle(chinese: Boolean) = title.shown(chinese)

    fun piece(id: String) =
        LibraryPiece(
            id = id,
            title = title,
            composer = composer,
            level = level,
            tags = tags,
            key = null,
            metre = null,
            durationSeconds = null,
            source = "imported",
            file = null,
            licence = null,
            attribution = null,
        )

    fun encode(): String =
        JsonObject(
            mapOf(
                "title" to title.json(),
                "composer" to composer.json(),
                "level" to (level?.let(::JsonPrimitive) ?: JsonNull),
                "tags" to JsonArray(tags.map(::JsonPrimitive)),
            ),
        ).toString()

    companion object {
        val LEVELS = 1..6

        /** Title and composer as the file names them; [fallbackTitle] (the file name) if it names none. */
        fun prefill(
            musicXml: String,
            fallbackTitle: String,
        ) = ImportDetails(split(ScoreImport.title(musicXml) ?: fallbackTitle), split(ScoreImport.composer(musicXml).orEmpty()))

        /**
         * A text goes in the Chinese half if it has Chinese characters, else the English one;
         * "小星星 / Twinkle" fills both (as on Windows).
         */
        fun split(text: String): Bilingual {
            val t = text.trim()
            val halves = t.split('/', limit = 2).map { it.trim() }
            return when {
                halves.size == 2 && hasChinese(halves[0]) && !hasChinese(halves[1]) -> Bilingual(halves[0], halves[1])
                hasChinese(t) -> Bilingual(t, "")
                else -> Bilingual("", t)
            }
        }

        /** "Folk, hands together；Waltz" → folk, hands-together, waltz (lower-case slugs, no repeats). */
        fun parseTags(text: String): Set<String> =
            text
                .split(',', ';', '，', '、', '；')
                .map { raw ->
                    raw
                        .lowercase()
                        .map { if (it in 'a'..'z' || it in '0'..'9') it else ' ' }
                        .joinToString("")
                        .split(' ')
                        .filter { it.isNotEmpty() }
                        .joinToString("-")
                }.filter { it.isNotEmpty() }
                .toCollection(LinkedHashSet())

        /** Null for a file that is not import details. */
        fun decode(text: String): ImportDetails? =
            runCatching {
                val o = Json.parseToJsonElement(text).jsonObject
                ImportDetails(
                    o.bilingual("title"),
                    o.bilingual("composer"),
                    (o["level"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.int?.takeIf { it in LEVELS },
                    o["tags"]
                        ?.jsonArray
                        ?.map { it.jsonPrimitive.content }
                        ?.toSet()
                        .orEmpty(),
                )
            }.getOrNull()?.takeIf { it.title.zh.isNotBlank() || it.title.en.isNotBlank() }

        private fun hasChinese(text: String) = text.any { it in '\u4e00'..'\u9fff' || it in '\u3400'..'\u4dbf' }

        private fun Bilingual.json() = JsonObject(mapOf("zh" to JsonPrimitive(zh), "en" to JsonPrimitive(en)))

        private fun JsonObject.bilingual(key: String): Bilingual {
            val o = get(key)?.jsonObject ?: return Bilingual("", "")
            return Bilingual(o["zh"]?.jsonPrimitive?.content.orEmpty(), o["en"]?.jsonPrimitive?.content.orEmpty())
        }
    }
}
