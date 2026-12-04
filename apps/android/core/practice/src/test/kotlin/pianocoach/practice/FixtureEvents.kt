package pianocoach.practice

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import pianocoach.score.ExpectedEvent

/** Reads an expected event of a fixture, with the R8.4 fields of the complex fixtures. */
internal fun JsonObject.toExpectedEvent(): ExpectedEvent {
    fun ints(k: String) = this[k]?.jsonArray?.map { it.jsonPrimitive.int }.orEmpty()
    return ExpectedEvent(
        measure = getValue("measure").jsonPrimitive.int,
        beat = getValue("beat").jsonPrimitive.double,
        pitches = ints("pitches"),
        quarter = this["quarter"]?.jsonPrimitive?.double ?: 0.0,
        occurrence = this["occurrence"]?.jsonPrimitive?.int ?: 1,
        graces = ints("graces"),
        ornaments = ints("ornaments"),
        arpeggio = this["arpeggio"]?.jsonPrimitive?.boolean ?: false,
    )
}

/** The fixture's `section`, with R8.10's `fromOccurrence`. */
internal fun JsonObject.toSection(): Section? =
    (this["section"] as? JsonObject)?.let {
        Section(it.getValue("from").jsonPrimitive.int, it.getValue("to").jsonPrimitive.int, it["fromOccurrence"]?.jsonPrimitive?.int ?: 1)
    }

/**
 * For a complex fixture: its full `expected` list must be what [PerformanceScore] reads from its
 * score, so the grading runs on the app's own events.
 */
internal fun checkComplexEvents(
    fixtures: java.io.File,
    fx: JsonObject,
    events: List<ExpectedEvent>,
) {
    val score = fx["score"]?.jsonPrimitive?.content ?: return
    val hands =
        pianocoach.score.HandSelection.valueOf(
            fx
                .getValue("hands")
                .jsonPrimitive.content
                .uppercase(),
        )
    val parsed = pianocoach.score.PerformanceScore.parse(java.io.File(fixtures, "complex/scores/$score.musicxml").readText())!!
    org.junit.Assert.assertEquals("$score/$hands", events, parsed.events(hands).map { it.copy(measureIndex = -1) })
}
