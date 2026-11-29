package pianocoach.profile

import kotlin.math.roundToInt

/**
 * Score zoom in percent (AN18, R8.11): 100% is the app's normal notation size, and Verovio lays
 * the systems out again for the view's width at any zoom, so they reflow instead of stretching.
 */
object ScoreZoom {
    const val MIN = 50
    const val MAX = 200
    const val DEFAULT = 100

    /** The steps the − and + buttons move between (the same as the Windows app). */
    val STEPS = listOf(50, 67, 75, 90, 100, 110, 125, 150, 175, 200)

    fun clamp(percent: Double): Int = if (percent.isFinite()) percent.roundToInt().coerceIn(MIN, MAX) else DEFAULT

    fun clamp(percent: Int): Int = percent.coerceIn(MIN, MAX)

    /** The next step above [percent]; a value between steps goes to the step above it. */
    fun zoomIn(percent: Int): Int = STEPS.firstOrNull { it > percent } ?: MAX

    /** The next step below [percent]. */
    fun zoomOut(percent: Int): Int = STEPS.lastOrNull { it < percent } ?: MIN

    /** The Verovio scale for a [base] scale (the screen's normal one) at [percent]. */
    fun scale(
        base: Int,
        percent: Int,
    ): Int = (base * clamp(percent) / 100.0).roundToInt().coerceAtLeast(1)
}
