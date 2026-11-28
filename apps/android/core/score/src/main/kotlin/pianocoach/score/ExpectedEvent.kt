package pianocoach.score

/** Which staves of a piano score the player practises (R1.2). */
enum class HandSelection(val staves: Set<Int>) {
    RIGHT(setOf(1)),
    LEFT(setOf(2)),
    BOTH(setOf(1, 2)),
}

/**
 * One note or chord the player must play (R1.4–R1.5).
 *
 * [pitches] are distinct MIDI note numbers in ascending order. [noteIds] are the
 * engraved note ids so the UI can highlight them; they are not part of matching.
 */
data class ExpectedEvent(
    val measure: Int,
    val beat: Double,
    val pitches: List<Int>,
    val quarter: Double = 0.0,
    val noteIds: List<String> = emptyList(),
)
