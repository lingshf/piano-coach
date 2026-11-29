package pianocoach.practice

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import pianocoach.score.HandSelection

/** One finished practice session as kept on the device (AN10). [section] null = the whole score. */
data class HistoryEntry(
    val id: String,
    val scoreId: String,
    val scoreTitle: String,
    val hands: HandSelection,
    val section: Section?,
    val goal: Int,
    val passes: Int,
    val cleanPasses: Int,
    val goalReached: Boolean,
    val accuracy: Double,
    val wrongNotes: Int,
    /** When the session finished, epoch milliseconds. */
    val finishedAtMs: Long,
    /** Practice time without pauses, as in the report. */
    val durationMs: Long,
)

/** The best accuracy for one section and hand selection of a score. */
data class SectionBest(
    val section: Section?,
    val hands: HandSelection,
    val best: HistoryEntry,
    val sessions: Int,
)

/**
 * Practice history (AN10): finished reports only, kept on the device and never uploaded. Free of
 * Android so the rules are unit tested; the app only reads and writes the file.
 */
object PracticeHistory {
    const val MAX_ENTRIES = 1000
    private const val VERSION = 1

    /** The entry for a finished [report], or null if the session has not finished. */
    fun entry(
        id: String,
        scoreId: String,
        scoreTitle: String,
        hands: HandSelection,
        section: Section?,
        goal: Int,
        report: PracticeReport,
        finishedAtMs: Long,
    ): HistoryEntry? {
        if (!report.finished) return null
        return HistoryEntry(
            id = id,
            scoreId = scoreId,
            scoreTitle = scoreTitle,
            hands = hands,
            section = section,
            goal = goal,
            passes = report.passes.size,
            cleanPasses = report.passes.count { it.clean },
            goalReached = report.goalReached,
            accuracy = report.accuracy,
            wrongNotes = report.wrongNoteCount,
            finishedAtMs = finishedAtMs,
            durationMs = report.elapsedMs,
        )
    }

    /** [entries] plus [entry]; only the newest [MAX_ENTRIES] are kept. */
    fun add(
        entries: List<HistoryEntry>,
        entry: HistoryEntry,
    ): List<HistoryEntry> = newestFirst(entries.filter { it.id != entry.id } + entry).take(MAX_ENTRIES)

    /** The sessions of one score, newest first. */
    fun forScore(
        entries: List<HistoryEntry>,
        scoreId: String,
    ): List<HistoryEntry> = newestFirst(entries.filter { it.scoreId == scoreId })

    /**
     * Best accuracy per section and hand selection of one score, whole score first, then by the
     * first measure. On equal accuracy the earlier session is the best.
     */
    fun bestBySection(
        entries: List<HistoryEntry>,
        scoreId: String,
    ): List<SectionBest> =
        entries
            .filter { it.scoreId == scoreId }
            .groupBy { it.section to it.hands }
            .map { (key, group) ->
                val best = group.sortedWith(compareByDescending<HistoryEntry> { it.accuracy }.thenBy { it.finishedAtMs }).first()
                SectionBest(key.first, key.second, best, group.size)
            }.sortedWith(
                compareBy<SectionBest>(
                    { it.section != null },
                    { it.section?.from ?: 0 },
                    { it.section?.fromOccurrence ?: 0 },
                    { it.section?.to ?: 0 },
                    { it.hands.ordinal },
                ),
            )

    private fun newestFirst(entries: List<HistoryEntry>) = entries.sortedWith(compareByDescending<HistoryEntry> { it.finishedAtMs }.thenBy { it.id })

    fun encode(entries: List<HistoryEntry>): String =
        JsonObject(
            mapOf(
                "version" to JsonPrimitive(VERSION),
                "entries" to JsonArray(entries.map(::toJson)),
            ),
        ).toString()

    /** The entries in [text]; throws [IllegalArgumentException] if it is not a history file. */
    fun decode(text: String): List<HistoryEntry> =
        try {
            val root = Json.parseToJsonElement(text).jsonObject
            require(root.getValue("version").jsonPrimitive.int == VERSION) { "Unknown history version" }
            root.getValue("entries").jsonArray.map { fromJson(it.jsonObject) }
        } catch (e: IllegalArgumentException) {
            throw e
        } catch (e: Exception) {
            throw IllegalArgumentException("Not a practice history file", e)
        }

    private fun toJson(e: HistoryEntry) =
        JsonObject(
            mapOf(
                "id" to JsonPrimitive(e.id),
                "scoreId" to JsonPrimitive(e.scoreId),
                "scoreTitle" to JsonPrimitive(e.scoreTitle),
                "hands" to JsonPrimitive(e.hands.name),
                "section" to
                    (
                        e.section?.let {
                            JsonArray(
                                listOfNotNull(
                                    JsonPrimitive(it.from),
                                    JsonPrimitive(it.to),
                                    it.fromOccurrence
                                        .takeIf { o ->
                                            o != 1
                                        }?.let(::JsonPrimitive),
                                ),
                            )
                        }
                            ?: JsonNull
                    ),
                "goal" to JsonPrimitive(e.goal),
                "passes" to JsonPrimitive(e.passes),
                "cleanPasses" to JsonPrimitive(e.cleanPasses),
                "goalReached" to JsonPrimitive(e.goalReached),
                "accuracy" to JsonPrimitive(e.accuracy),
                "wrongNotes" to JsonPrimitive(e.wrongNotes),
                "finishedAtMs" to JsonPrimitive(e.finishedAtMs),
                "durationMs" to JsonPrimitive(e.durationMs),
            ),
        )

    private fun fromJson(o: JsonObject): HistoryEntry {
        fun p(key: String) = o.getValue(key).jsonPrimitive
        val section = o["section"]?.takeIf { it != JsonNull }?.jsonArray
        return HistoryEntry(
            id = p("id").content,
            scoreId = p("scoreId").content,
            scoreTitle = p("scoreTitle").content,
            hands = HandSelection.valueOf(p("hands").content),
            section = section?.let { Section(it[0].jsonPrimitive.int, it[1].jsonPrimitive.int, it.getOrNull(2)?.jsonPrimitive?.int ?: 1) },
            goal = p("goal").int,
            passes = p("passes").int,
            cleanPasses = p("cleanPasses").int,
            goalReached = p("goalReached").boolean,
            accuracy = p("accuracy").double,
            wrongNotes = p("wrongNotes").int,
            finishedAtMs = p("finishedAtMs").long,
            durationMs = p("durationMs").long,
        )
    }
}
