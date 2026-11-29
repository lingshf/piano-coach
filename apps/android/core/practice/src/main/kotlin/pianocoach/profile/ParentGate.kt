package pianocoach.profile

import kotlin.random.Random

/**
 * The parent gate (D11): the sum of two two-digit numbers, which a young child cannot answer by
 * tapping or holding a button. A new question each time it is shown.
 */
data class ParentGate(
    val a: Int,
    val b: Int,
) {
    val question: String get() = "$a + $b = ?"

    fun accepts(answer: String) = answer.trim().toIntOrNull() == a + b

    companion object {
        fun next(random: Random = Random.Default) = ParentGate(random.nextInt(10, 100), random.nextInt(10, 100))
    }
}
