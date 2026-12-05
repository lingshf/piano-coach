package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.ui.duration
import org.junit.Assert.assertEquals
import org.junit.Test

class DurationTextTest {
    @Test
    fun anHourOrMoreShowsTheHour() {
        assertEquals("0:00", duration(0))
        assertEquals("59:59", duration(3_599_999))
        assertEquals("1:00:00", duration(3_600_000))
        assertEquals("1:07:22", duration(4_042_000))
        assertEquals("12:03:04", duration(43_384_000))
    }
}
