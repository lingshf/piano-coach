package pianocoach.score

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put

/**
 * The fingers the user set, per piece (by piece id), each by note index with the pitch it was set on
 * (docs/fingering.md). Kept as `{"pieces": {"<piece id>": {"<index>": {"pitch": "C4", "finger": 2}}}}`;
 * finger 0 shows none.
 */
class FingerMarks private constructor(
    private val pieces: MutableMap<String, MutableMap<Int, FingerMark>>,
) {
    /** The marks on [piece] (a copy). */
    fun of(piece: String): Map<Int, FingerMark> = pieces[piece].orEmpty().toMap()

    /** Sets the finger on a note (0 for none), or with null removes the mark so the score or a suggestion shows again. */
    fun set(
        piece: String,
        index: Int,
        pitch: String,
        finger: Int?,
    ) {
        if (finger != null) {
            require(finger in 0..5) { "A finger is 0 (none) to 5, not $finger" }
            pieces.getOrPut(piece) { HashMap() }[index] = FingerMark(pitch, finger)
        } else {
            val marks = pieces[piece] ?: return
            marks.remove(index)
            if (marks.isEmpty()) pieces.remove(piece)
        }
    }

    /** Forgets every mark on [piece]; true when there were some. */
    fun forget(piece: String): Boolean = pieces.remove(piece) != null

    fun encode(): String =
        buildJsonObject {
            put(
                "pieces",
                buildJsonObject {
                    for ((piece, marks) in pieces.toSortedMap()) {
                        put(
                            piece,
                            buildJsonObject {
                                for ((index, mark) in marks.toSortedMap()) {
                                    put(
                                        index.toString(),
                                        buildJsonObject {
                                            put("pitch", mark.pitch)
                                            put("finger", mark.finger)
                                        },
                                    )
                                }
                            },
                        )
                    }
                },
            )
        }.toString()

    companion object {
        fun empty() = FingerMarks(HashMap())

        /** The marks in [json]; unusable entries are left out. Throws if it is not a JSON object. */
        fun decode(json: String): FingerMarks {
            val root = Json.parseToJsonElement(json) as? JsonObject ?: throw IllegalArgumentException("The fingering file is not a JSON object")
            val pieces = HashMap<String, MutableMap<Int, FingerMark>>()
            for ((piece, notes) in root["pieces"] as? JsonObject ?: JsonObject(emptyMap())) {
                val map = HashMap<Int, FingerMark>()
                for ((key, mark) in notes as? JsonObject ?: continue) {
                    val index = key.toIntOrNull()?.takeIf { it >= 0 } ?: continue
                    val m = mark as? JsonObject ?: continue
                    val pitch = (m["pitch"] as? JsonPrimitive)?.takeIf { it.isString }?.content ?: continue
                    val finger = (m["finger"] as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull?.takeIf { it in 0..5 } ?: continue
                    map[index] = FingerMark(pitch, finger)
                }
                if (map.isNotEmpty()) pieces[piece] = map
            }
            return FingerMarks(pieces)
        }
    }
}
