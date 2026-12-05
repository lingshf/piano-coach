package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import pianocoach.score.HandSelection

/**
 * One profile's practice settings for one piece (R10.8, R14.7), kept across launches and restored
 * when the piece opens. Mode and goal are not part of them; neither is the ladder's start step,
 * which comes from the history (R11.5). A piece with none opens with these defaults.
 */
data class PieceSettings(
    val hands: HandSelection = HandSelection.BOTH,
    /** null = the whole piece. */
    val section: Section? = null,
    val tempoPercent: Int = 100,
    val tempoLadder: Boolean = false,
    val chunks: Boolean = false,
    val handsInTurn: Boolean = false,
    val metronome: Boolean = false,
)

/** `settings-<profile>.json`: every piece's [PieceSettings] of one profile, by history id. */
object PieceSettingsFile {
    const val VERSION = 1

    fun encode(pieces: Map<String, PieceSettings>): String =
        JsonObject(
            mapOf(
                "version" to JsonPrimitive(VERSION),
                "pieces" to JsonObject(pieces.toSortedMap().mapValues { (_, s) -> toJson(s) }),
            ),
        ).toString()

    /**
     * The settings in [text]; throws [IllegalArgumentException] if it is not a settings file of this
     * version. A piece whose settings cannot be read is left out, so it opens with the defaults; a
     * setting missing from a piece is off (or its default).
     */
    fun decode(text: String): Map<String, PieceSettings> {
        val pieces =
            try {
                val root = Json.parseToJsonElement(text).jsonObject
                require(root.getValue("version").jsonPrimitive.int == VERSION) { "Unknown settings version" }
                root.getValue("pieces").jsonObject
            } catch (e: IllegalArgumentException) {
                throw e
            } catch (e: Exception) {
                throw IllegalArgumentException("Not a practice settings file", e)
            }
        return pieces.mapNotNull { (id, json) -> fromJson(json)?.let { id to it } }.toMap()
    }

    private fun toJson(s: PieceSettings) =
        JsonObject(
            mapOf(
                "hands" to JsonPrimitive(s.hands.name.lowercase()),
                "section" to (
                    s.section?.let {
                        JsonObject(
                            mapOf("from" to JsonPrimitive(it.from), "to" to JsonPrimitive(it.to), "fromOccurrence" to JsonPrimitive(it.fromOccurrence)),
                        )
                    } ?: JsonNull
                ),
                "tempoPercent" to JsonPrimitive(s.tempoPercent),
                "tempoLadder" to JsonPrimitive(s.tempoLadder),
                "chunks" to JsonPrimitive(s.chunks),
                "handsInTurn" to JsonPrimitive(s.handsInTurn),
                "metronome" to JsonPrimitive(s.metronome),
            ),
        )

    private fun fromJson(json: JsonElement): PieceSettings? =
        try {
            val o = json.jsonObject

            fun flag(key: String) = o[key]?.jsonPrimitive?.boolean ?: false
            val section =
                o["section"]?.takeIf { it != JsonNull }?.jsonObject?.let {
                    val from = it.getValue("from").jsonPrimitive.int
                    val to = it.getValue("to").jsonPrimitive.int
                    val occurrence = it["fromOccurrence"]?.jsonPrimitive?.int ?: 1
                    require(from >= 1 && to >= 1 && occurrence >= 1)
                    Section(from, to, occurrence)
                }
            val percent = o["tempoPercent"]?.jsonPrimitive?.int ?: 100
            require(percent in TempoSession.MIN_PERCENT..TempoSession.MAX_PERCENT)
            val chunks = flag("chunks")
            PieceSettings(
                hands =
                    HandSelection.valueOf(
                        o
                            .getValue("hands")
                            .jsonPrimitive.content
                            .uppercase(),
                    ),
                section = section,
                tempoPercent = percent,
                tempoLadder = flag("tempoLadder"),
                chunks = chunks,
                // Chunks and hands in turn exclude each other (R13.2).
                handsInTurn = flag("handsInTurn") && !chunks,
                metronome = flag("metronome"),
            )
        } catch (e: Exception) {
            null
        }
}
