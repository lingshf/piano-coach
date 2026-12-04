package pianocoach.practice

import org.junit.Assert.assertEquals
import org.junit.Test
import pianocoach.score.ExpectedEvent
import pianocoach.score.HandSelection

/** M0's #169 R3 regression: ladder accuracy is first-try over completed events of all passes (R5). */
class LadderAccuracyTest {
    @Test
    fun accuracyUsesCompletedEventsAcrossAllFinishedPasses() {
        val events = List(8) { ExpectedEvent(it / 4 + 1, (it % 4 + 1).toDouble(), listOf(60 + it), quarter = it.toDouble()) }
        val first = TempoSession(events, markedBpm = 120.0, countInBeats = 0)
        first.start(1000)
        first.play(1, 1000)
        first.play(60, 1000)
        val a = first.report(10000)
        val second = TempoSession(events, markedBpm = 120.0, countInBeats = 0)
        second.start(1000)
        repeat(8) { second.play(60 + it, 1000L + it * 500) }
        val b = second.report(10000)
        assertEquals(1, a.completedEvents)
        assertEquals(0, a.firstTryEvents)
        assertEquals(8, b.completedEvents)
        assertEquals(8, b.firstTryEvents)
        val ladder = TempoLadder(100)
        ladder.pass(false)
        ladder.pass(true)
        val entry = PracticeHistory.ladderEntry("id", "piece", "Piece", HandSelection.BOTH, null, ladder.record()!!, listOf(a, b), 10000)!!
        assertEquals(8.0 / 9.0, entry.accuracy, 1e-6)
    }
}
