package pianocoach.practice

/** Stars for one saved practice (R9, D11): 60 %, 80 % and 95 % first-try, compared in whole numbers. */
object Stars {
    const val MAX = 3

    /** Wait mode: the R5 accuracy, once at least one pass is complete. */
    fun forWait(
        completedEvents: Int,
        firstTryEvents: Int,
        passes: Int,
    ): Int = if (passes < 1) 0 else of(firstTryEvents, completedEvents)

    /** Tempo mode: first-try events out of all events, so missed ones count; only a finished run earns stars. */
    fun forTempo(
        totalEvents: Int,
        firstTryEvents: Int,
        finished: Boolean,
    ): Int = if (!finished) 0 else of(firstTryEvents, totalEvents)

    fun of(report: PracticeReport): Int = forWait(report.completedEvents, report.firstTryEvents, report.passes.size)

    fun of(report: TempoReport): Int = forTempo(report.totalEvents, report.firstTryEvents, report.finished)

    private fun of(
        firstTry: Int,
        out: Int,
    ): Int {
        if (out <= 0) return 0
        val f = 100L * firstTry
        return when {
            f >= 95L * out -> 3
            f >= 80L * out -> 2
            f >= 60L * out -> 1
            else -> 0
        }
    }
}
