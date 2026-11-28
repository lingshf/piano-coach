package pianocoach.practice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import pianocoach.score.ExpectedEvent

/** Platform-specific cases not covered by the shared fixtures (R3 record cap, R4.3 pass limit, R5 restart). */
class PracticeSessionTest {
    private val oneNote = listOf(ExpectedEvent(1, 1.0, listOf(60)))

    @Test
    fun passLimitFinishesTheSession() {
        val s = PracticeSession(oneNote, goal = 2, passLimit = 100)
        repeat(99) { i ->
            assertEquals(NoteResult.WRONG, s.play(61, i * 10L))
            assertEquals(NoteResult.PASS_COMPLETED, s.play(60, i * 10L + 1))
        }
        assertEquals(NoteResult.PASS_LIMIT_REACHED, s.play(60, 2000))
        assertTrue(s.finished)
        assertFalse(s.goalReached)
        assertEquals(NoteResult.IGNORED, s.play(60, 2001))
        assertEquals(100, s.report(3000).passes.size)
    }

    @Test
    fun wrongNoteRecordsAreCappedButCounted() {
        val s = PracticeSession(oneNote)
        repeat(1005) { s.play(61, it.toLong()) }
        val r = s.report(2000)
        assertEquals(PracticeSession.MAX_WRONG_RECORDS, r.wrongNotes.size)
        assertEquals(1005, r.wrongNoteCount)
    }

    @Test
    fun restartClearsProgressButKeepsSectionAndGoal() {
        val events = oneNote + ExpectedEvent(2, 1.0, listOf(62))
        val s = PracticeSession(events, Section(2, 2), goal = 1)
        assertEquals(NoteResult.WRONG, s.play(60, 0))
        assertEquals(NoteResult.PASS_COMPLETED, s.play(62, 10))
        s.restart()
        val r = s.report(100)
        assertEquals(0, r.completedEvents)
        assertEquals(0, r.elapsedMs)
        assertEquals(1.0, r.accuracy, 0.0)
        assertEquals(NoteResult.GOAL_REACHED, s.play(62, 200))
    }

    @Test
    fun pauseBeforeFirstNoteDoesNotStartClock() {
        val s = PracticeSession(oneNote)
        s.pause(0)
        s.resume(500)
        assertEquals(0, s.report(1000).elapsedMs)
    }
}
