package pianocoach.practice

import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

/** Practice days and the daily goal of one profile (D11), from its saved sessions. A day counts in the device's time zone. */
object PracticeDays {
    private fun day(
        e: HistoryEntry,
        zone: ZoneId,
    ): LocalDate = Instant.ofEpochMilli(e.finishedAtMs).atZone(zone).toLocalDate()

    /** Monday to Sunday of [today]'s week, true where at least one session finished that day. */
    fun week(
        entries: List<HistoryEntry>,
        today: LocalDate,
        zone: ZoneId,
    ): List<Boolean> {
        val monday = today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        val days = entries.map { day(it, zone) }.toSet()
        return (0L until 7L).map { monday.plusDays(it) in days }
    }

    /** Practice time (without pauses) of the sessions that finished on [day]. */
    fun practisedMs(
        entries: List<HistoryEntry>,
        day: LocalDate,
        zone: ZoneId,
    ): Long = entries.filter { day(it, zone) == day }.sumOf { it.durationMs.coerceAtLeast(0) }

    /** Days in a row with practice, ending today, or yesterday while today has none yet. */
    fun streak(
        entries: List<HistoryEntry>,
        today: LocalDate,
        zone: ZoneId,
    ): Int {
        val days = entries.map { day(it, zone) }.toSet()
        var d = if (today in days) today else today.minusDays(1)
        var n = 0
        while (d in days) {
            n++
            d = d.minusDays(1)
        }
        return n
    }
}
