package pianocoach.practice

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import pianocoach.score.HandSelection

/** AN31: a profile's practice settings of each piece survive a round trip; a bad piece opens with the defaults. */
class PieceSettingsTest {
    @Test
    fun everySettingOfEveryPieceSurvivesARoundTrip() {
        val pieces =
            mapOf(
                "bundled:twinkle.musicxml" to
                    PieceSettings(HandSelection.LEFT, Section(5, 3, 2), 65, tempoLadder = true, handsInTurn = true, metronome = true),
                "imported:mine.musicxml" to PieceSettings(HandSelection.RIGHT, Section(1, 4), chunks = true),
                "private:abc" to PieceSettings(),
            )
        assertEquals(pieces, PieceSettingsFile.decode(PieceSettingsFile.encode(pieces)))
    }

    @Test
    fun aPieceThatCannotBeReadIsLeftOutAndMissingSettingsAreOff() {
        val text =
            """
            {"version":1,"pieces":{
              "bad":{"hands":"sideways"},
              "slow":{"hands":"both","tempoPercent":5},
              "both":{"hands":"right","chunks":true,"handsInTurn":true},
              "old":{"hands":"left","section":{"from":2,"to":3}}
            }}
            """.trimIndent()
        assertEquals(
            mapOf(
                "both" to PieceSettings(HandSelection.RIGHT, chunks = true),
                "old" to PieceSettings(HandSelection.LEFT, Section(2, 3)),
            ),
            PieceSettingsFile.decode(text),
        )
    }

    @Test
    fun anotherVersionOrNoSettingsFileIsRefused() {
        assertThrows(IllegalArgumentException::class.java) { PieceSettingsFile.decode("""{"version":2,"pieces":{}}""") }
        assertThrows(IllegalArgumentException::class.java) { PieceSettingsFile.decode("{not json") }
    }
}
