package pianocoach.practice

import org.junit.Assert.assertEquals
import org.junit.Test
import pianocoach.score.HandSelection
import java.time.LocalDate
import java.time.ZoneId

class PracticeDaysTest {
    private val zone = ZoneId.of("Asia/Shanghai")

    private fun at(
        date: String,
        time: String = "10:00",
        ms: Long = 60_000,
    ) = HistoryEntry(
        "$date$time",
        "s",
        "S",
        HandSelection.BOTH,
        null,
        1,
        1,
        1,
        true,
        1.0,
        0,
        java.time.LocalDateTime
            .parse("${date}T$time")
            .atZone(zone)
            .toInstant()
            .toEpochMilli(),
        ms,
    )

    // 2026-11-25 is a Wednesday.
    private val today = LocalDate.parse("2026-11-25")

    @Test
    fun weekRunsMondayToSundayInTheDeviceZone() {
        val e = listOf(at("2026-11-23", "05:00"), at("2026-11-25", "23:59"), at("2026-11-22"), at("2026-11-30"))
        assertEquals(listOf(true, false, true, false, false, false, false), PracticeDays.week(e, today, zone))
        assertEquals(listOf(false, false, true, false, false, false, false), PracticeDays.week(e, today, ZoneId.of("UTC")))
    }

    @Test
    fun todaysPracticeTimeAddsItsSessions() {
        val e = listOf(at("2026-11-25", "08:00", 120_000), at("2026-11-25", "20:00", 300_000), at("2026-11-24", ms = 999_000))
        assertEquals(420_000L, PracticeDays.practisedMs(e, today, zone))
    }

    @Test
    fun streakEndsTodayOrYesterday() {
        val e = listOf(at("2026-11-21"), at("2026-11-23"), at("2026-11-24"))
        assertEquals(2, PracticeDays.streak(e, today, zone))
        assertEquals(3, PracticeDays.streak(e + at("2026-11-25"), today, zone))
        assertEquals(0, PracticeDays.streak(e, today.plusDays(1), zone))
        assertEquals(0, PracticeDays.streak(emptyList(), today, zone))
    }
}
