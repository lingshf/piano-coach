package pianocoach.score

/** Which staves of a piano score the player practises (R1.2). */
enum class HandSelection(val staves: Set<Int>) {
    RIGHT(setOf(1)),
    LEFT(setOf(2)),
    BOTH(setOf(1, 2)),
}

/**
 * One note or chord the player must play (R1.4–R1.5, R8.4).
 *
 * [pitches] are distinct MIDI note numbers in ascending order. [noteIds] are the
 * engraved note ids so the UI can highlight them; they are not part of matching.
 * [occurrence], [graces], [ornaments] and [arpeggio] are the R8.4 fields; [measureIndex] is the
 * 0-based `<measure>` element the event was written in (-1 when unknown), used only to find its
 * engraved notes.
 */
data class ExpectedEvent(
    val measure: Int,
    val beat: Double,
    val pitches: List<Int>,
    val quarter: Double = 0.0,
    val noteIds: List<String> = emptyList(),
    val occurrence: Int = 1,
    val graces: List<Int> = emptyList(),
    val ornaments: List<Int> = emptyList(),
    val arpeggio: Boolean = false,
    val measureIndex: Int = -1,
)
