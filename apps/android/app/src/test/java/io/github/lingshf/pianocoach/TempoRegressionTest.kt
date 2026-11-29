package io.github.lingshf.pianocoach

import io.github.lingshf.pianocoach.practice.TempoController
import org.junit.Assert.assertEquals
import org.junit.Test
import pianocoach.input.KeyEvent
import pianocoach.practice.Section
import pianocoach.practice.TempoGrade
import pianocoach.practice.TempoResult
import pianocoach.practice.TempoSession
import pianocoach.score.ExpectedEvent

class TempoRegressionTest {
    private val threeFour =
        listOf(
            ExpectedEvent(1, 1.0, listOf(60), quarter = 0.0),
            ExpectedEvent(1, 2.0, listOf(62), quarter = 1.0),
            ExpectedEvent(1, 3.0, listOf(64), quarter = 2.0),
            ExpectedEvent(2, 1.0, listOf(65), quarter = 3.0),
        )

    @Test
    fun anAlreadyArrivedNoteSurvivesDeliveryLongerThanFiftyMilliseconds() {
        var now = 1000L
        val controller = TempoController { now }
        controller.prepare(threeFour, null, 120.0, 100)
        controller.begin()
        val receivedAt =
            now +
                controller.view.value!!
                    .nextDueMs!!
                    .toLong() + 250
        now = receivedAt + 51

        controller.tick()
        val result = controller.onKey(KeyEvent.Played(60, 90, receivedAt))

        assertEquals(TempoResult.LATE, result)
    }

    @Test
    fun openingAReportDoesNotExpireAnAlreadyArrivedNoteWithinDeliveryGrace() {
        var now = 1000L
        val controller = TempoController { now }
        controller.prepare(threeFour, null, 120.0, 100)
        controller.begin()
        val receivedAt =
            now +
                controller.view.value!!
                    .nextDueMs!!
                    .toLong() + 250
        now = receivedAt + 1

        controller.report()
        val result = controller.onKey(KeyEvent.Played(60, 90, receivedAt))

        assertEquals(TempoResult.LATE, result)
    }

    @Test
    fun aOneMeasureSectionKeepsTheThreeFourCountIn() {
        assertEquals(3, TempoSession(threeFour, markedBpm = 120.0).countInBeats)
        val section = TempoSession(threeFour, Section(1, 1), markedBpm = 120.0)
        assertEquals(3, section.countInBeats)
        assertEquals(1500.0, section.due.first(), 0.001)
    }

    @Test
    fun theLastOrOnlyMeasureOfASectionKeepsItsLength() {
        val section = TempoSession(threeFour + ExpectedEvent(3, 1.0, listOf(67), quarter = 6.0), Section(3, 3))
        assertEquals(3, section.countInBeats)
        // One standalone 3/4 measure: only the score's measure lengths know it, so the app passes them in.
        val alone = threeFour.filter { it.measure == 1 }
        assertEquals(4, TempoSession(alone).countInBeats)
        assertEquals(3, TempoSession(alone, countInBeats = TempoSession.countInFromQuarters(3.0)).countInBeats)
    }

    @Test
    fun aNotePlayedBeforePauseButDeliveredAfterIsGradedByItsStamp() {
        var now = 1000L
        val controller = TempoController { now }
        controller.prepare(threeFour, null, 120.0, 100)
        controller.begin()
        val playedAt =
            now +
                controller.view.value!!
                    .nextDueMs!!
                    .toLong() + 20
        now = playedAt + 30
        controller.pause()
        now += 5_000
        assertEquals(TempoResult.ON_TIME, controller.onKey(KeyEvent.Played(60, 90, playedAt)))
        // A note stamped while paused is not graded.
        assertEquals(TempoResult.IGNORED, controller.onKey(KeyEvent.Played(62, 90, playedAt + 100)))
        controller.resume()
        assertEquals(1, controller.view.value!!.next)
        assertEquals(false, controller.view.value!!.paused)
    }

    @Test
    fun aNoteStampedBeforeStartStaysIgnoredAndLateRegradesReachTheReport() {
        var now = 1000L
        val controller = TempoController { now }
        controller.prepare(threeFour, null, 120.0, 100)
        controller.begin()
        assertEquals(TempoResult.IGNORED, controller.onKey(KeyEvent.Played(60, 90, 900)))
        val due =
            controller.view.value!!
                .nextDueMs!!
                .toLong()
        now += 10_000
        controller.tick()
        assertEquals(true, controller.view.value!!.finished)
        assertEquals(
            TempoGrade.MISSED,
            controller
                .report()!!
                .grades
                .first()
                .grade,
        )
        assertEquals(TempoResult.ON_TIME, controller.onKey(KeyEvent.Played(60, 90, 1000 + due)))
        assertEquals(
            TempoGrade.ON_TIME,
            controller
                .report()!!
                .grades
                .first()
                .grade,
        )
    }
}
